# audit-package: comfyui linux
# audit-review: Drop once upstream split attention slices uneven token counts.
_: _final: prev: {
  comfyui = prev.comfyui.overrideAttrs (old: {
    # Split attention skips slicing when the token count is not divisible by
    # the step count, so low-memory retries repeat the same full allocation.
    postPatch = (old.postPatch or "") + ''
      substituteInPlace comfy/ldm/modules/attention.py \
        --replace-fail \
          'slice_size = q.shape[1] // steps if (q.shape[1] % steps) == 0 else q.shape[1]' \
          'slice_size = math.ceil(q.shape[1] / steps)'
    '';
  });
}
