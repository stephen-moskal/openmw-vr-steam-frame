# Attic: superseded fixes

Kept for reference only. **Don't apply these.** The current build uses the `openmw-vr-0.51-rc1` tag and the
patches in [`../../patches`](../../patches). See [JOURNAL.md](../JOURNAL.md) for the story.

## Fixes for the `openmw-vr` branch (`c87d820`)

The branch tip that OpenMW-VR's docs point to doesn't compile on Linux. These changes got it building; the
release tag contains equivalent or better fixes for all of them.

- [`branch-merge-fallout.patch`](branch-merge-fallout.patch) restores
  `World::getActivationDistancePlusTelekinesis()` and drops the obsolete "force shaders" argument from a
  `recreateShaders()` call.
- Include paths and a rename, applied with `sed`:

  ```sh
  sed -i 's|<extern/oics/tinyxml.h>|<extern/oics/tinyxml/tinyxml.h>|' \
      components/xr/interactionprofiles.cpp apps/openmw/mwvr/openxrinput.cpp
  sed -i 's|<extern/oics/ICSInputControlSystem.h>|<oics/ICSInputControlSystem.h>|' apps/openmw/mwvr/vrinputmanager.cpp
  sed -i 's/mDistanceToFacedObject/mDistanceToFocusObject/; s/getFacedObject()/getFocusObject()/' \
      apps/openmw/mwworld/worldimp.cpp
  ```

Even when built, the branch draws every VR GUI panel upside down (an extra texture-matrix flip in
`components/myguiplatform/myguirendermanager.cpp`), which the tag removes.

## A wrong fix

[`03-gl-swapchain-flip.patch`](03-gl-swapchain-flip.patch) adds an opt-in `OPENMW_VR_FLIP_SWAPCHAIN=1` that
flips each eye vertically when copying it into SteamVR's swapchain. We wrote it believing SteamVR on the Frame
read OpenGL images top row first. It doesn't: SteamVR handles OpenGL orientation correctly, and the flip
turns the world upside down. The real problem was the branch's GUI flip above.

## An experiment that became patch 11

[`experiment-fewer-frame-interruptions.patch`](experiment-fewer-frame-interruptions.patch) adds two
environment variables that each switch off one of the engine's mid-frame detours, to measure what they cost
on the Frame's tile-based GPU (bench series 12 to 14): `OPENMW_SKIP_OPAQUE_DEPTH_COPY` and
`OPENMW_SKIP_DISTORTION_PASS`. The depth copy turned out to decide whether frames arrive in time among
trees (and to cost a third by SteamVR's figure, which is not the whole frame: the driver's own record,
later, put it at 0.6 ms of a frame's 8.7); the distortion pass, nothing measurable. [Patch 11](../../patches/11-skip-unused-opaque-depth-copy.patch)
replaces the first switch with a real condition (the copy is made when something reads it), and the second
was dropped. Applies to the pinned tag after patches 01 to 10, in place of patch 11.
