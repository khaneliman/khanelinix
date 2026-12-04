#ifndef _DARWIN_C_SOURCE
#define _DARWIN_C_SOURCE
#endif

#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../sketchybar.h"

#if !defined(MAC_OS_VERSION_12_0) || __MAC_OS_X_VERSION_MAX_ALLOWED < 120000
#define kAudioObjectPropertyElementMain kAudioObjectPropertyElementMaster
#endif

static const float kDefaultStep = 0.0625f;
static const float kSketchyBarDelta = 1e-2f;
static const char *kIslandBarName = "dynamic-island-sketchybar";
static const char *kDisplayServicesPath =
    "/System/Library/PrivateFrameworks/DisplayServices.framework/"
    "DisplayServices";

typedef int (*ds_get_brightness_fn)(CGDirectDisplayID, float *);
typedef int (*ds_set_brightness_fn)(CGDirectDisplayID, float);
typedef bool (*ds_can_change_brightness_fn)(CGDirectDisplayID);

static float clamp01(float value) {
  if (value < 0.0f) {
    return 0.0f;
  }
  if (value > 1.0f) {
    return 1.0f;
  }
  return value;
}

static bool parse_step(const char *arg, float *out_step) {
  if (!arg || arg[0] == '\0') {
    return false;
  }
  char *end = NULL;
  float parsed = strtof(arg, &end);
  if (end == arg || *end != '\0' || !isfinite(parsed) || parsed <= 0.0f) {
    return false;
  }
  *out_step = parsed > 1.0f ? 1.0f : parsed;
  return true;
}

static void load_symbol(void *handle, const char *name, void *dest,
                        size_t size) {
  void *sym = dlsym(handle, name);
  memcpy(dest, &sym, size);
}

static void trigger_island(const char *event_name, int percent) {
  char msg[128];
  int written =
      snprintf(msg, sizeof(msg), "--trigger %s INFO=%d", event_name, percent);
  if (written < 0 || (size_t)written >= sizeof(msg)) {
    return;
  }
  setenv("BAR_NAME", kIslandBarName, 1);
  // sketchybar() exits 0 when the target bar is not running; call last.
  sketchybar(msg);
}

static bool has_settable_property(AudioObjectID device,
                                  const AudioObjectPropertyAddress *addr) {
  if (!AudioObjectHasProperty(device, addr)) {
    return false;
  }
  Boolean settable = false;
  if (AudioObjectIsPropertySettable(device, addr, &settable) != noErr) {
    return false;
  }
  return settable;
}

static AudioObjectID default_output_device(void) {
  AudioObjectID device = kAudioObjectUnknown;
  uint32_t size = sizeof(device);
  AudioObjectPropertyAddress addr = {
      kAudioHardwarePropertyDefaultOutputDevice,
      kAudioObjectPropertyScopeGlobal,
      kAudioObjectPropertyElementMain,
  };
  if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, NULL,
                                 &size, &device) != noErr) {
    return kAudioObjectUnknown;
  }
  return device;
}

static bool read_mute_elem(AudioObjectID device,
                           AudioObjectPropertyElement elem, uint32_t *out) {
  AudioObjectPropertyAddress addr = {
      kAudioDevicePropertyMute,
      kAudioObjectPropertyScopeOutput,
      elem,
  };
  if (!AudioObjectHasProperty(device, &addr)) {
    return false;
  }
  uint32_t size = sizeof(*out);
  return AudioObjectGetPropertyData(device, &addr, 0, NULL, &size, out) ==
         noErr;
}

static bool read_muted(AudioObjectID device, bool *out_muted) {
  uint32_t main_mute = 0;
  uint32_t ch1_mute = 0;
  bool ok_main =
      read_mute_elem(device, kAudioObjectPropertyElementMain, &main_mute);
  bool ok_ch1 = read_mute_elem(device, 1, &ch1_mute);
  if (!ok_main && !ok_ch1) {
    *out_muted = false;
    return false;
  }
  *out_muted = (ok_main && main_mute != 0) || (ok_ch1 && ch1_mute != 0);
  return true;
}

static bool write_muted(AudioObjectID device, uint32_t muted) {
  const AudioObjectPropertyElement elems[3] = {
      kAudioObjectPropertyElementMain,
      1,
      2,
  };
  bool wrote = false;
  for (size_t i = 0; i < 3; ++i) {
    AudioObjectPropertyAddress addr = {
        kAudioDevicePropertyMute,
        kAudioObjectPropertyScopeOutput,
        elems[i],
    };
    if (has_settable_property(device, &addr) &&
        AudioObjectSetPropertyData(device, &addr, 0, NULL, sizeof(muted),
                                   &muted) == noErr) {
      wrote = true;
    }
  }
  return wrote;
}

static bool read_scalar_elem(AudioObjectID device,
                             AudioObjectPropertySelector selector,
                             AudioObjectPropertyElement elem, float *out_vol) {
  AudioObjectPropertyAddress addr = {
      selector,
      kAudioObjectPropertyScopeOutput,
      elem,
  };
  if (!AudioObjectHasProperty(device, &addr)) {
    return false;
  }
  uint32_t size = sizeof(*out_vol);
  return AudioObjectGetPropertyData(device, &addr, 0, NULL, &size, out_vol) ==
         noErr;
}

static bool read_volume(AudioObjectID device, float *out_vol) {
  if (read_scalar_elem(device,
                       kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                       kAudioObjectPropertyElementMain, out_vol)) {
    return true;
  }
  if (read_scalar_elem(device, kAudioDevicePropertyVolumeScalar,
                       kAudioObjectPropertyElementMain, out_vol)) {
    return true;
  }
  return read_scalar_elem(device, kAudioDevicePropertyVolumeScalar, 1, out_vol);
}

static bool write_volume(AudioObjectID device, float volume) {
  AudioObjectPropertyAddress virtual_addr = {
      kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      kAudioObjectPropertyScopeOutput,
      kAudioObjectPropertyElementMain,
  };
  if (has_settable_property(device, &virtual_addr) &&
      AudioObjectSetPropertyData(device, &virtual_addr, 0, NULL, sizeof(volume),
                                 &volume) == noErr) {
    return true;
  }

  AudioObjectPropertyAddress main_addr = {
      kAudioDevicePropertyVolumeScalar,
      kAudioObjectPropertyScopeOutput,
      kAudioObjectPropertyElementMain,
  };
  if (has_settable_property(device, &main_addr) &&
      AudioObjectSetPropertyData(device, &main_addr, 0, NULL, sizeof(volume),
                                 &volume) == noErr) {
    return true;
  }

  bool wrote = false;
  for (AudioObjectPropertyElement ch = 1; ch <= 2; ++ch) {
    AudioObjectPropertyAddress ch_addr = {
        kAudioDevicePropertyVolumeScalar,
        kAudioObjectPropertyScopeOutput,
        ch,
    };
    if (has_settable_property(device, &ch_addr) &&
        AudioObjectSetPropertyData(device, &ch_addr, 0, NULL, sizeof(volume),
                                   &volume) == noErr) {
      wrote = true;
    }
  }
  return wrote;
}

static int handle_volume(bool up, float step) {
  AudioObjectID device = default_output_device();
  if (device == kAudioObjectUnknown) {
    fprintf(stderr, "sketchy_osd: no default output device\n");
    return 1;
  }

  float prev_vol = 0.0f;
  if (!read_volume(device, &prev_vol)) {
    return 0;
  }
  prev_vol = clamp01(prev_vol);

  bool prev_muted = false;
  read_muted(device, &prev_muted);
  float effective_before = prev_muted ? 0.0f : prev_vol;

  if (prev_muted) {
    write_muted(device, 0);
  }

  float next_vol = clamp01(prev_vol + (up ? step : -step));
  if (!write_volume(device, next_vol)) {
    return 0;
  }

  if (fabsf(next_vol - effective_before) <= kSketchyBarDelta) {
    trigger_island("volume_change", (int)lroundf(next_vol * 100.0f));
  }
  return 0;
}

static int handle_mute(void) {
  AudioObjectID device = default_output_device();
  if (device == kAudioObjectUnknown) {
    fprintf(stderr, "sketchy_osd: no default output device\n");
    return 1;
  }

  bool prev_muted = false;
  if (!read_muted(device, &prev_muted)) {
    return 0;
  }

  float vol = 0.0f;
  read_volume(device, &vol);
  vol = clamp01(vol);
  float effective_before = prev_muted ? 0.0f : vol;

  uint32_t next_muted = prev_muted ? 0u : 1u;
  if (!write_muted(device, next_muted)) {
    return 0;
  }

  float effective_after = next_muted ? 0.0f : vol;
  if (fabsf(effective_after - effective_before) <= kSketchyBarDelta) {
    trigger_island("volume_change", (int)lroundf(effective_after * 100.0f));
  }
  return 0;
}

static int handle_brightness(bool up, float step) {
  void *ds = dlopen(kDisplayServicesPath, RTLD_LAZY);
  if (!ds) {
    fprintf(stderr, "sketchy_osd: unable to load DisplayServices\n");
    return 1;
  }

  ds_get_brightness_fn get_brightness = NULL;
  ds_set_brightness_fn set_brightness = NULL;
  ds_can_change_brightness_fn can_change = NULL;
  load_symbol(ds, "DisplayServicesGetBrightness", &get_brightness,
              sizeof(get_brightness));
  load_symbol(ds, "DisplayServicesSetBrightness", &set_brightness,
              sizeof(set_brightness));
  load_symbol(ds, "DisplayServicesCanChangeBrightness", &can_change,
              sizeof(can_change));

  if (!get_brightness || !set_brightness) {
    dlclose(ds);
    fprintf(stderr, "sketchy_osd: missing DisplayServices brightness symbols\n");
    return 1;
  }

  CGDirectDisplayID target = kCGNullDirectDisplay;
  float prev = 0.0f;
  CGDirectDisplayID main_did = CGMainDisplayID();
  if ((!can_change || can_change(main_did)) &&
      get_brightness(main_did, &prev) == 0) {
    target = main_did;
  } else {
    CGDirectDisplayID displays[16];
    uint32_t count = 0;
    if (CGGetActiveDisplayList(16, displays, &count) == kCGErrorSuccess) {
      for (uint32_t i = 0; i < count; ++i) {
        if ((!can_change || can_change(displays[i])) &&
            get_brightness(displays[i], &prev) == 0) {
          target = displays[i];
          break;
        }
      }
    }
  }

  if (target == kCGNullDirectDisplay) {
    dlclose(ds);
    return 0;
  }

  prev = clamp01(prev);
  float next = clamp01(prev + (up ? step : -step));
  if (set_brightness(target, next) != 0) {
    dlclose(ds);
    return 0;
  }
  dlclose(ds);

  if (fabsf(next - prev) <= kSketchyBarDelta) {
    trigger_island("brightness_change", (int)lroundf(next * 100.0f));
  }
  return 0;
}

static void print_usage(FILE *stream) {
  fprintf(stream,
          "Usage:\n"
          "  sketchy_osd volume <up|down> [step]\n"
          "  sketchy_osd mute\n"
          "  sketchy_osd brightness <up|down> [step]\n"
          "  sketchy_osd --help\n");
}

int main(int argc, char **argv) {
  if (argc >= 2 &&
      (strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "-h") == 0)) {
    print_usage(stdout);
    return 0;
  }

  if (argc == 2 && strcmp(argv[1], "mute") == 0) {
    return handle_mute();
  }

  if (argc >= 3 && (strcmp(argv[1], "volume") == 0 ||
                    strcmp(argv[1], "brightness") == 0)) {
    bool up;
    if (strcmp(argv[2], "up") == 0) {
      up = true;
    } else if (strcmp(argv[2], "down") == 0) {
      up = false;
    } else {
      print_usage(stderr);
      return 2;
    }

    float step = kDefaultStep;
    if (argc >= 4 && !parse_step(argv[3], &step)) {
      fprintf(stderr, "sketchy_osd: invalid step '%s'\n", argv[3]);
      return 2;
    }
    if (argc > 4) {
      print_usage(stderr);
      return 2;
    }

    if (strcmp(argv[1], "volume") == 0) {
      return handle_volume(up, step);
    }
    return handle_brightness(up, step);
  }

  print_usage(stderr);
  return 2;
}
