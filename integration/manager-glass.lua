-- Frost Manager and standard Omarchy bar popups. Hyprland blur is the fallback.
hl.layer_rule({
  match = { namespace = "^(stillpilot-manager-glass|omarchy-keyboard-panel)$" },
  blur = true,
  ignore_alpha = 0.41,
  xray = false,
})
local hg = hl.plugin and hl.plugin.hyprglass
if not hg then return end
-- Refract the backdrop at the card contour, leaving QML text and controls sharp.
hg.preset("manager_sheet", {
  inherits = "clear",
  glass_opacity = 1.0,
  blur_strength = 1.35,
  blur_iterations = 2,
  refraction_strength = 0.88,
  lens_distortion = 0,
  chromatic_aberration = 0.62,
  fresnel_reflection = 0.12,
  fresnel_strength = 0.20,
  specular_strength = 0.13,
  edge_height = 24,
  edge_thickness_px = 18,
  saturation = 1.5,
  dark = { brightness = 1, contrast = 1 },
})
hg.layer("stillpilot-manager-glass", {
  preset = "manager_sheet", mask_mode = "contour", mask_threshold = 0.41, mask_feather = 0.04,
})
hg.layer("omarchy-keyboard-panel", {
  preset = "manager_sheet", mask_mode = "contour", mask_threshold = 0.41, mask_feather = 0.04,
})
