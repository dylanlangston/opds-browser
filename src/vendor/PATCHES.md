# Patches to vendored sources

The files under `src/vendor/` are upstream sources from LuaRocks, kept as they
are except for the changes below.

| library | file | change |
|---|---|---|
| Penlight 1.14.0 | `pl/tablex.lua` (`cycle_aware_copy`) | Copy loop keys and values into new locals instead of assigning to the `pairs()` variables, which Lua 5.5 makes const. |
| Penlight 1.14.0 | `pl/compat.lua` | Guard `_G.package` and `package.searchpath`: the InkApp sandbox has no `package` library. |
| Penlight 1.14.0 | `pl/utils.lua` | Guard `io.stdout`: the InkApp sandbox has no `io` library. |
| Penlight 1.14.0 | `pl/types.lua` | Guard `getmetatable(io.stdout)` for the same reason. |

The device runs Lua 5.5, so `make test-lua55` runs the Lua test suite on that
exact version.
