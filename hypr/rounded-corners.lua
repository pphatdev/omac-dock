-- Written by the Omac Dock plugin (pphat.omac-dock): rounds window corners,
-- and the border around them, to sit with the dock's rounded shelf. The dock
-- copies this into Hyprland's toggles while it runs and removes it when the
-- plugin is turned off or "Round Window Corners" is unchecked in its menu.
hl.config({
  decoration = {
    rounding = 10,
    rounding_power = 1,
  },
})
