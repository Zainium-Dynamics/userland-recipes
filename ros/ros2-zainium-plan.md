# ROS 2 on Zainium OS — userland integration plan

Goal: make ROS 2 installable and usable on Zainium OS as a **userland** package set
(`userland-recipes`), without touching the sealed base beyond the runtime libraries it
genuinely needs.

## 0. The one decision that shapes everything: glibc, not musl

ROS 2 and its dependency tree (Fast-DDS, Poco, console_bridge, the rosidl generators,
numpy, and most message packages) are built and tested on glibc. A musl port is a
research project on its own — locale, `dlopen`/`dlsym` corner cases, `backtrace`,
`-pthread` assumptions, and vendored libs that `#ifdef __GLIBC__`. Zainium already runs
glibc alongside the musl base (`sys-resolver set glibc`), so:

- **Build and ship ROS 2 for the glibc toolchain.** This is the only realistic v1.
- A musl build stays a "someday / patches welcome" note, not a goal.

Everything below assumes the glibc compiler, glibc Python, and glibc runtime libraries.

## 1. Target release and middleware

- **Distro:** pin one ROS 2 LTS and stay on it — **Jazzy Jalisco** (LTS, supported to
  2029) is the safe first target. Record the exact `ros2.repos` commit set so builds
  are reproducible.
- **DDS / RMW:** default to **Cyclone DDS** first, not Fast-DDS. Cyclone is a much
  smaller, cleaner CMake build (fewer vendored deps, no Poco), which removes the biggest
  build headache. Fast-DDS can come later as a second `rmw` package.

## 2. Layout under DHS

ROS 2 is prefix-relocatable (ament uses `AMENT_PREFIX_PATH`, `setup.bash` sets env from
wherever the tree lives). Install the whole distro under one userland prefix:

```
/overlayer/zexlib/union/opt/ros/jazzy/      # the colcon install/ tree
/overlayer/zexlib/union/opt/ros/jazzy/setup.bash  (and setup.sh / local_setup)
```

- A profile.d snippet (`etc/profile.d/ros2.sh` in the package) can optionally source
  `local_setup.sh`, or we leave sourcing manual (`ros2env` helper) to avoid slowing
  every shell.
- Any stray hard-coded `/usr`/`/opt` lookups are caught by `sys_resolver` at runtime, so
  binaries that expect FHS paths still resolve.

## 3. Build method — colcon bundle, not per-package recipes

Hundreds of ROS packages as individual ZEXBUILDs is not workable. Instead:

1. One recipe fetches the pinned `ros2.repos` with `vcs import` (or a pre-made source
   tarball) into `build()`.
2. It builds the whole workspace once with **colcon** against the glibc toolchain,
   producing a single `install/` prefix.
3. `package()` installs that prefix into the payload under `opt/ros/jazzy`.

So ROS 2 ships as a **small number of fat packages**, not hundreds:

- `ros2-jazzy-core`   — rclcpp, rclpy, rcl, rmw + Cyclone DDS, rosidl, std_msgs,
  `ros2` CLI, demo talker/listener. This is the milestone.
- `ros2-jazzy-base`   — tf2, geometry/sensor/nav messages, common utilities (phase 2).
- `ros2-jazzy-desktop`— rviz2 and friends (needs Qt + OGRE; phase 3, maybe never).
- `ros2-jazzy-dev`    — headers + cmake config into userland, for building ROS nodes.

## 4. Dependencies

**Build-time (needs_toolchain, glibc side):** gcc/g++ (glibc), cmake, ninja, make,
pkgconf, python3 + pip, colcon, ament tools, numpy, lark, empy, pybind11, Eigen,
tinyxml2, libyaml, OpenSSL, asio, spdlog, fmt, console_bridge headers. Per the
build-time-pkgs rule, pure build tools live in `userland-recipes`; shared `.so`s that the
runtime needs go to `syshub` with a `-dev` subpackage.

**Runtime (.so needed to run nodes):** glibc libstdc++, Python 3 + numpy, OpenSSL,
libyaml, tinyxml2, Eigen (header-only), Cyclone DDS runtime. Decide per-lib whether it
already exists in `syshub` (reuse) or must be added. Prefer reusing what `syshub` ships;
add only the genuinely missing ones.

## 5. Phases (each is a shippable milestone)

- **Phase 0 — spike:** build `ros2-jazzy-core` with Cyclone DDS on the glibc toolchain in
  a throwaway tree. Prove `ros2 run demo_nodes_cpp talker` ↔ `listener` works across two
  terminals, and `ros2 topic list`/`echo`. This answers "does it even build and run on
  Zainium" before any packaging.
- **Phase 1 — package core:** turn the spike into `ros2-jazzy-core` ZEXBUILD(s), install
  under `opt/ros/jazzy`, add the env helper, document `source`-ing. Open PR; user builds.
- **Phase 2 — base:** tf2 + the common message sets, Python nodes (rclpy) confirmed.
- **Phase 3 — tooling/desktop:** rviz2 etc. Only if Qt/OGRE on glibc is painless; large.

## 6. Open questions / risks

- Does `syshub` glibc ship everything colcon needs, or do we add a batch of `-dev`
  userland recipes first? (Audit before Phase 0.)
- colcon/ament sometimes bake absolute build paths into generated cmake/python; check the
  install tree is relocatable, else add a small relocation pass (the `replant` tool may
  help here).
- Python entry points and `AMENT_PREFIX_PATH` under the union path — verify rclpy nodes
  find their packages.
- Build time and size: the core bundle is large; keep it out of the ISO (userland only,
  installed on demand), consistent with the no-bloat rule.

## 7. Constraints to honour

- Recipes only — **no host builds from me**; write the ZEXBUILD(s) + PR, the user builds
  and extracts.
- Own toolchain via `needs_toolchain`; call tools from the Zainium prefix.
- Terse recipe comments; maintainer "Zainium Dynamics".
- Honest scope: v1 is glibc + Cyclone DDS + ros_core. No claim of full ROS 2 desktop or
  musl support until it actually works.
