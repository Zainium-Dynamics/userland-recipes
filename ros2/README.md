# ros2/ — Zainium ROS 2 tooling (build-time only)

Not shipped to users. Helpers for putting ROS 2 into Zainium userland
(/overlayer/zexlib/union). The actual packages are normal recipes in this repo's
letter folders (f/fmt, t/tinyxml2, ...); these files only drive source fetch and
dependency mapping.

- ros2-zainium-plan.md  — plan: glibc build, Cyclone DDS, colcon bundle, union install
- ros2-clone.sh         — shallow-clone full ROS 2 source (rolling) into ./ros2-lyrical
- zainium-rosdep.toml   — "apna rosdep": each package.xml dep key -> zex | pip | skip
- ros2-resolve-deps.sh  — deps + map -> external-deps.txt + resolve-report.txt
- recipes-needed.txt    — verified C++ / -dev libs that need zex recipes

Flow: clone -> resolve-deps -> write the `via="zex"` recipes (this repo) ->
`pip install` the `via="pip"` ones into union -> colcon build with rosdep bypassed.
Paths in the scripts target the build host.
