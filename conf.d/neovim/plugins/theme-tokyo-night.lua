-- Baseline Tokyo Night colorscheme for non-Omarchy machines (macOS & headless Linux).
-- On Omarchy, ~/.config/nvim/lua/plugins/theme.lua is managed by Omarchy's theme engine.
return {
  {
    "folke/tokyonight.nvim",
    lazy = false,
    priority = 1000,
    opts = { style = "night" },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "tokyonight-night",
    },
  },
}
