---
name: project-nvim-textobjects-api
description: nvim-treesitter-textobjects keymaps are hand-wired in nixvim's keymaps list, not via plugins.treesitter-textobjects.settings
metadata:
  type: project
---

`modules/home-manager/programs/command-line/nvim/default.nix` enables `plugins.treesitter-textobjects`
but defines the `af`/`if`/`ac`/`ic`/`aa`/`ia` keymaps directly in the top-level `keymaps` list, calling
`require("nvim-treesitter-textobjects.select").select_textobject(...)`, instead of putting a `select`
block inside `plugins.treesitter-textobjects.settings`.

**Why:** Upstream nvim-treesitter-textobjects refactored its config so textobject keymaps are no longer
set via `require("nvim-treesitter.configs").setup({ textobjects = ... })`. nixvim's `settings` option
still generates the old-style setup call, so a `select`/`move` block there is silently ignored (see
nix-community/nixvim#4216, fixed by routing keymaps through nixvim's own `keymaps` API instead).

**How to apply:** If nixvim's treesitter-textobjects module is updated to natively generate the new
keymap-based API, the hand-rolled keymaps in the `keymaps` list can be removed in favor of a `settings`
block. Until then, don't try to configure select/move/swap behavior via `plugins.treesitter-textobjects.settings`
— it won't take effect.
