// vrstats: prints SteamVR's own frame counters for the game that is running, for scripts/bench.sh.
//
// SteamVR writes its summary of a session (frames presented, reprojected, dropped) to its log only when
// the game exits, and that summary includes loading. Two calls of this program, one before and one after
// the measured part of a run, give the same counters for that part alone. The second line averages the
// compositor's timing of the most recent frames, which is where the time the GPU really spent can be read.
//
// Build (on the headset; SteamVR ships the library and the header):
//   g++ -O2 -I/opt/steamvr/tools/hellovr_vulkan_linux/src/openvr/headers vrstats.cpp
//       -L/opt/steamvr/bin/linuxarm64 -lopenvr_api -Wl,-rpath,/opt/steamvr/bin/linuxarm64 -o vrstats
// It connects as a background application: it starts nothing and takes no focus.
//
//   vrstats --remove-setting SECTION KEY
// removes one of SteamVR's settings (steam.app.<id> preferredRefreshRate, say), which SteamVR's own
// command-line tool can set but not remove. bench.sh uses it to put a setting back to "not set".
#include <openvr.h>

#include <cstdio>
#include <cstring>
#include <ctime>
#include <vector>

int main(int argc, char** argv)
{
    const bool removeSetting = argc == 4 && std::strcmp(argv[1], "--remove-setting") == 0;
    if (argc != 1 && !removeSetting)
    {
        std::fprintf(stderr, "usage: vrstats | vrstats --remove-setting SECTION KEY\n");
        return 2;
    }

    vr::EVRInitError error = vr::VRInitError_None;
    vr::VR_Init(&error, vr::VRApplication_Background);
    if (error != vr::VRInitError_None)
    {
        std::fprintf(stderr, "vrstats: %s\n", vr::VR_GetVRInitErrorAsEnglishDescription(error));
        return 1;
    }

    if (removeSetting)
    {
        vr::EVRSettingsError settingsError = vr::VRSettingsError_None;
        vr::VRSettings()->RemoveKeyInSection(argv[2], argv[3], &settingsError);
        if (settingsError != vr::VRSettingsError_None)
            std::fprintf(stderr, "vrstats: %s\n", vr::VRSettings()->GetSettingsErrorNameFromEnum(settingsError));
        vr::VR_Shutdown();
        return settingsError == vr::VRSettingsError_None ? 0 : 1;
    }

    timespec now{};
    clock_gettime(CLOCK_MONOTONIC, &now);
    vr::Compositor_CumulativeStats total{};
    vr::VRCompositor()->GetCumulativeStats(&total, sizeof(total));
    std::printf("time %.3f pid %u presents %u dropped %u reprojected %u submits %u\n",
        now.tv_sec + now.tv_nsec * 1e-9, total.m_nPid, total.m_nNumFramePresents, total.m_nNumDroppedFrames,
        total.m_nNumReprojectedFrames, total.m_nNumFrameSubmits);

    std::vector<vr::Compositor_FrameTiming> timings(256);
    for (auto& timing : timings)
        timing.m_nSize = sizeof(vr::Compositor_FrameTiming);
    const uint32_t count = vr::VRCompositor()->GetFrameTimings(timings.data(), static_cast<uint32_t>(timings.size()));
    double scene = 0, all = 0, compositor = 0, interval = 0, shown = 0;
    for (uint32_t i = 0; i < count; ++i)
    {
        scene += timings[i].m_flPreSubmitGpuMs;
        all += timings[i].m_flTotalRenderGpuMs;
        compositor += timings[i].m_flCompositorRenderGpuMs;
        interval += timings[i].m_flClientFrameIntervalMs;
        shown += timings[i].m_nNumFramePresents;
    }
    const double n = count ? count : 1;
    std::printf("frames %u scene_gpu_ms %.2f total_gpu_ms %.2f compositor_gpu_ms %.2f interval_ms %.2f shown_per_frame %.3f\n",
        count, scene / n, all / n, compositor / n, interval / n, shown / n);

    vr::VR_Shutdown();
    return 0;
}
