{ pkgs, lib, config, inputs, variables, ... }:
let
  # Nvim follows variables.theme: themes with a real nixvim colorscheme plugin
  # use it directly; everything else (monochrome, typewriter, ...) falls back
  # to base16 with its background/foreground ramp (base00-07) pulled from
  # config.theme.colors, while syntax categories (base08-0F) stay on fixed,
  # distinct non-purple hues — plain monochrome/tokyonight-style grayscale or
  # purple-heavy ramps made syntax categories too hard to tell apart.
  nvimColorschemeMap = {
    nord        = "nord";
    gruvbox     = "gruvbox";
    dracula     = "dracula-nvim";
    "tokyo-night" = "tokyonight";
  };
  nvimColorscheme = nvimColorschemeMap.${variables.theme} or "base16";
  nvimLualineTheme = "auto";

  # vimtex's own texlivePackage option defaults to scheme-medium, which is
  # missing titlesec/enumitem/microtype; pin it to the same combine used in
  # extraPackages so there's only ever one (complete) TeX Live in nvim's PATH.
  texlivePkg = pkgs.texlive.combine {
    inherit (pkgs.texlive) scheme-medium titlesec enumitem microtype;
  };

  # nvim's own baked texlivePkg always wins over PATH, so a project-local
  # direnv/flake TeX Live is otherwise invisible to vimtex's \ll. Route the
  # compile through `direnv exec .` instead: if the project has an .envrc
  # (e.g. a flake providing extra texlive packages), that environment's
  # `latexmk` is used; if not, this is a harmless passthrough to nvim's own.
  vimtexLatexmkWrapper = pkgs.writeShellScriptBin "vimtex-latexmk" ''
    exec direnv exec . latexmk "$@"
  '';
in
{
  imports = [ inputs.nixvim.homeModules.nixvim ];

  options = {
    nvim.enable = lib.mkEnableOption "Enable nvim home-manager configuration";
  };

  config = lib.mkIf config.nvim.enable {
    home.packages = [ pkgs.bear pkgs.cmake ];

    programs.nixvim = {
      enable = true;
      nixpkgs.source = inputs.nixpkgs;
      viAlias = true;
      vimAlias = true;
      vimdiffAlias = true;
      defaultEditor = true;

      globals = {
        mapleader = " ";
        loaded_netrw = 1;
        loaded_netrwPlugin = 1;
      };

      opts = {
        number = true;
        relativenumber = true;
        expandtab = true;
        shiftwidth = 2;
        tabstop = 2;
        wrap = false;
        swapfile = false;
        backup = false;
        hlsearch = false;
        incsearch = true;
        termguicolors = true;
        scrolloff = 8;
        updatetime = 50;
        colorcolumn = "80";

      };

      autoCmd = [
        {
          event = "FileType";
          pattern = "python";
          command = "setlocal shiftwidth=4 tabstop=4 softtabstop=4";
        }
        {
          event = "FileType";
          pattern = [ "c" "cpp" ];
          command = "setlocal shiftwidth=4 tabstop=4 softtabstop=4";
        }
        {
          event = "FileType";
          pattern = [ "c" "cpp" ];
          callback.__raw = "function() _G.maybe_run_bear() end";
        }
        {
          event = "FileType";
          pattern = "markdown";
          command = "setlocal wrap linebreak";
        }
        {
          event = "FileType";
          pattern = "tex";
          command = "setlocal wrap linebreak";
        }
        {
          event = [ "BufWritePost" "BufReadPost" "InsertLeave" ];
          callback.__raw = "function() require('lint').try_lint() end";
        }
        {
          event = "VimEnter";
          callback.__raw = ''
            function(data)
              local directory = vim.fn.isdirectory(data.file) == 1
              if directory then
                vim.cmd.cd(data.file)
                require("nvim-tree.api").tree.open()
              end
            end
          '';
        }
      ];

      colorschemes.nord.enable         = nvimColorscheme == "nord";
      colorschemes.gruvbox.enable      = nvimColorscheme == "gruvbox";
      colorschemes.dracula-nvim.enable = nvimColorscheme == "dracula-nvim";
      colorschemes.tokyonight.enable   = nvimColorscheme == "tokyonight";
      colorschemes.base16 = {
        enable = nvimColorscheme == "base16";
        colorscheme = {
          base00 = config.theme.colors.background;    base01 = config.theme.colors.backgroundAlt;
          base02 = config.theme.colors.surface;        base03 = config.theme.colors.border;
          base04 = config.theme.colors.textDim;        base05 = config.theme.colors.text;
          base06 = config.theme.colors.textBright;     base07 = config.theme.colors.textBright;
          base08 = "#e06c75"; base09 = "#d19a66"; base0A = "#e5c07b"; base0B = "#98c379";
          base0C = "#56b6c2"; base0D = "#61afef"; base0E = "#7f9bbf"; base0F = "#be5046";
        };
      };

      extraPackages = with pkgs; [
        wl-clipboard
        xclip
        ripgrep
        fd
        gcc
        git
        tree-sitter
        nodejs
        texlivePkg
        nixfmt
        stylua
        black
        shfmt
        prettier
        ruff
        eslint_d
        shellcheck
        hadolint
      ];

      extraConfigLua = ''
        if os.getenv("WAYLAND_DISPLAY") then
          vim.g.clipboard = {
            name = 'wl-clipboard',
            copy = {
              ['+'] = 'wl-copy',
              ['*'] = 'wl-copy',
            },
            paste = {
              ['+'] = 'wl-paste --no-newline',
              ['*'] = 'wl-paste --no-newline',
            },
            cache_enabled = 1,
          }
        end

        function _G.browse_directory()
          vim.ui.input({ prompt = "Enter directory path: ", default = vim.fn.getcwd() .. "/" }, function(input)
            if input then
              local expanded_path = vim.fn.expand(input)
              if vim.fn.isdirectory(expanded_path) == 1 then
                vim.cmd("cd " .. vim.fn.fnameescape(expanded_path))
                require("nvim-tree.api").tree.open()
                vim.notify("Changed directory to: " .. expanded_path)
              else
                vim.notify("Not a valid directory: " .. input, vim.log.levels.ERROR)
              end
            end
          end)
        end

        local cmp_autopairs = require('nvim-autopairs.completion.cmp')
        require('cmp').event:on('confirm_done', cmp_autopairs.on_confirm_done())

        local bear_checked_projects = {}

        local function find_build_root(start_dir)
          local found = vim.fs.find({ "Makefile", "makefile", "CMakeLists.txt" }, { upward = true, path = start_dir })
          if #found == 0 then
            return nil, nil
          end
          local kind = (vim.fs.basename(found[1]) == "CMakeLists.txt") and "cmake" or "make"
          return vim.fs.dirname(found[1]), kind
        end

        local function find_project_root(build_root)
          local found = vim.fs.find({ ".git" }, { upward = true, path = build_root })
          if #found == 0 then
            return build_root
          end
          return vim.fs.dirname(found[1])
        end

        local function has_any_compile_commands(project_root)
          return #vim.fn.glob(project_root .. "/**/compile_commands.json", true, true) > 0
        end

        local function read_json(path)
          local f = io.open(path, "r")
          if not f then
            return {}
          end
          local content = f:read("*a")
          f:close()
          local ok, decoded = pcall(vim.json.decode, content)
          return (ok and decoded) or {}
        end

        local function merge_compile_commands(src_path, dest_path)
          local src = read_json(src_path)
          local dest = read_json(dest_path)
          local seen = {}
          for _, e in ipairs(dest) do
            seen[e.file .. "\0" .. e.directory] = true
          end
          for _, e in ipairs(src) do
            local key = e.file .. "\0" .. e.directory
            if not seen[key] then
              table.insert(dest, e)
              seen[key] = true
            end
          end
          local out = io.open(dest_path, "w")
          out:write(vim.json.encode(dest))
          out:close()
        end

        local function on_generated(obj, project_root, tool_desc)
          vim.schedule(function()
            if obj.code == 0 and has_any_compile_commands(project_root) then
              vim.notify("compile_commands.json updated, restarting LSP", vim.log.levels.INFO)
              pcall(vim.cmd, "LspRestart")
            else
              vim.notify(tool_desc .. " failed:\n" .. (obj.stderr or ""), vim.log.levels.WARN)
            end
          end)
        end

        local function generate_compile_commands(root, kind, project_root)
          local db_path = project_root .. "/compile_commands.json"
          if kind == "make" then
            vim.notify("Running `bear -- make` in " .. root .. "...", vim.log.levels.INFO)
            vim.system({ "bear", "--append", "--output", db_path, "--", "make" }, { cwd = root, text = true }, function(obj)
              on_generated(obj, project_root, "bear -- make")
            end)
          else
            local build_dir = root .. "/build"
            vim.notify("Running cmake configure in " .. root .. "...", vim.log.levels.INFO)
            vim.system(
              { "cmake", "-S", root, "-B", build_dir, "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" },
              { text = true },
              function(obj)
                if obj.code == 0 then
                  local generated = build_dir .. "/compile_commands.json"
                  if vim.fn.filereadable(generated) == 1 then
                    merge_compile_commands(generated, db_path)
                  end
                end
                on_generated(obj, project_root, "cmake configure")
              end
            )
          end
        end

        function _G.maybe_run_bear()
          local root, kind = find_build_root(vim.fn.expand("%:p:h"))
          if not root then
            return
          end
          local project_root = find_project_root(root)
          if bear_checked_projects[project_root] then
            return
          end
          bear_checked_projects[project_root] = true

          if has_any_compile_commands(project_root) then
            return
          end

          local tool = (kind == "make") and "`bear -- make`" or "`cmake` (CMAKE_EXPORT_COMPILE_COMMANDS)"
          local choice = vim.fn.confirm(
            "No compile_commands.json found in " .. root .. ".\nRun " .. tool .. " there to give the LSP full project context?",
            "&Yes\n&No",
            2
          )
          if choice ~= 1 then
            return
          end

          generate_compile_commands(root, kind, project_root)
        end

        function _G.run_bear_here()
          local root, kind = find_build_root(vim.fn.expand("%:p:h"))
          if not root then
            vim.notify("No Makefile or CMakeLists.txt found above the current file", vim.log.levels.WARN)
            return
          end
          local project_root = find_project_root(root)
          generate_compile_commands(root, kind, project_root)
        end

        vim.api.nvim_create_user_command("BearBuild", "lua run_bear_here()", {
          desc = "Run bear -- make for the current file's project and merge into compile_commands.json",
        })
      '';

      keymaps = [
        { mode = "n"; key = "<leader>ee"; action = ":NvimTreeToggle<CR>"; options.desc = "Toggle file explorer"; }
        { mode = "n"; key = "<leader>ef"; action = ":NvimTreeFocus<CR>"; options.desc = "Focus file explorer"; }
        { mode = "n"; key = "<leader>ff"; action = "<cmd>Telescope find_files<cr>"; options.desc = "Find files"; }
        { mode = "n"; key = "<leader>fg"; action = "<cmd>Telescope live_grep<cr>"; options.desc = "Live grep"; }
        { mode = "n"; key = "<leader>fb"; action = "<cmd>Telescope buffers<cr>"; options.desc = "Find buffers"; }
        { mode = "n"; key = "<leader>fh"; action = "<cmd>Telescope help_tags<cr>"; options.desc = "Help tags"; }
        { mode = "n"; key = "<leader>fr"; action = "<cmd>Telescope oldfiles<cr>"; options.desc = "Recent files"; }
        { mode = "n"; key = "<leader>fs"; action = "<cmd>Telescope lsp_document_symbols<cr>"; options.desc = "Document symbols"; }
        { mode = "n"; key = "<leader>fS"; action = "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>"; options.desc = "Workspace symbols"; }
        { mode = "n"; key = "<leader>gg"; action = "<cmd>Neogit<cr>"; options.desc = "Open Neogit"; }
        { mode = "n"; key = "<leader>gc"; action = "<cmd>Neogit commit<cr>"; options.desc = "Git commit"; }
        { mode = "n"; key = "<leader>gp"; action = "<cmd>Neogit pull<cr>"; options.desc = "Git pull"; }
        { mode = "n"; key = "<leader>gP"; action = "<cmd>Neogit push<cr>"; options.desc = "Git push"; }
        { mode = "n"; key = "<leader>gb"; action = "<cmd>Telescope git_branches<cr>"; options.desc = "Git branches"; }
        { mode = "n"; key = "<leader>gs"; action = "<cmd>Telescope git_status<cr>"; options.desc = "Git status"; }
        { mode = "n"; key = "<leader>tt"; action = "<cmd>Trouble diagnostics toggle<cr>"; options.desc = "Toggle diagnostics"; }
        { mode = "n"; key = "<leader>td"; action = "<cmd>Trouble diagnostics toggle filter.buf=0<cr>"; options.desc = "Document diagnostics"; }
        { mode = "n"; key = "<leader>tq"; action = "<cmd>Trouble qflist toggle<cr>"; options.desc = "Quickfix list"; }
        { mode = "n"; key = "<leader>tl"; action = "<cmd>Trouble loclist toggle<cr>"; options.desc = "Location list"; }
        { mode = "n"; key = "<leader>ft"; action = "<cmd>TodoTelescope<cr>"; options.desc = "Find TODOs"; }
        { mode = "n"; key = "<leader>fk"; action = "<cmd>Telescope keymaps<cr>"; options.desc = "Find keymaps"; }
        { mode = "n"; key = "<leader>sr"; action = "<cmd>GrugFar<cr>"; options.desc = "Search and replace"; }
        { mode = "v"; key = "<leader>sr"; action.__raw = ''function() require("grug-far").with_visual_selection() end''; options.desc = "Search and replace (selection)"; }
        { mode = "n"; key = "]t"; action.__raw = ''function() require("todo-comments").jump_next() end''; options.desc = "Next TODO"; }
        { mode = "n"; key = "[t"; action.__raw = ''function() require("todo-comments").jump_prev() end''; options.desc = "Previous TODO"; }
        { mode = [ "n" "v" ]; key = "<leader>y"; action = ''"+y''; options.desc = "Yank to clipboard"; }
        { mode = [ "n" "v" ]; key = "<leader>p"; action = ''"+p''; options.desc = "Paste from clipboard"; }
        { mode = "n"; key = "<leader>Y"; action = ''"+Y''; options.desc = "Yank line to clipboard"; }
        { mode = "v"; key = "<leader>d"; action = ''"_d''; options.desc = "Delete to black hole"; }
        { mode = "n"; key = "gd"; action.__raw = "vim.lsp.buf.definition"; options.desc = "Go to definition"; }
        { mode = "n"; key = "gD"; action.__raw = "vim.lsp.buf.declaration"; options.desc = "Go to declaration"; }
        { mode = "n"; key = "gi"; action.__raw = "vim.lsp.buf.implementation"; options.desc = "Go to implementation"; }
        { mode = "n"; key = "go"; action.__raw = "vim.lsp.buf.type_definition"; options.desc = "Go to type definition"; }
        { mode = "n"; key = "K"; action.__raw = "vim.lsp.buf.hover"; options.desc = "Hover documentation"; }
        { mode = "n"; key = "<leader>ca"; action.__raw = "vim.lsp.buf.code_action"; options.desc = "Code action"; }
        { mode = "n"; key = "gr"; action.__raw = "vim.lsp.buf.references"; options.desc = "References"; }
        { mode = "n"; key = "<leader>cd"; action.__raw = "vim.lsp.buf.definition"; options.desc = "Go to definition"; }
        { mode = "n"; key = "<leader>cD"; action.__raw = "vim.lsp.buf.declaration"; options.desc = "Go to declaration"; }
        { mode = "n"; key = "<leader>ci"; action.__raw = "vim.lsp.buf.implementation"; options.desc = "Go to implementation"; }
        { mode = "n"; key = "<leader>ct"; action.__raw = "vim.lsp.buf.type_definition"; options.desc = "Go to type definition"; }
        { mode = "n"; key = "<leader>cr"; action.__raw = "vim.lsp.buf.rename"; options.desc = "Rename"; }
        { mode = "n"; key = "<leader>cR"; action.__raw = "vim.lsp.buf.references"; options.desc = "References"; }
        { mode = "n"; key = "<leader>ck"; action.__raw = "vim.lsp.buf.hover"; options.desc = "Hover documentation"; }
        { mode = "n"; key = "<leader>cs"; action.__raw = "vim.lsp.buf.signature_help"; options.desc = "Signature help"; }
        { mode = "n"; key = "<leader>cf"; action.__raw = "function() require('conform').format({ async = true, lsp_format = 'fallback' }) end"; options.desc = "Format buffer"; }
        { mode = "n"; key = "<leader>cb"; action.__raw = "function() _G.run_bear_here() end"; options.desc = "Run bear -- make here"; }
        { mode = "n"; key = "[d"; action.__raw = "vim.diagnostic.goto_prev"; options.desc = "Previous diagnostic"; }
        { mode = "n"; key = "]d"; action.__raw = "vim.diagnostic.goto_next"; options.desc = "Next diagnostic"; }
        { mode = "n"; key = "<leader>d"; action.__raw = "vim.diagnostic.open_float"; options.desc = "Show diagnostics"; }
        { mode = "n"; key = "<leader>bn"; action = ":bnext<CR>"; options.desc = "Next buffer"; }
        { mode = "n"; key = "<leader>bp"; action = ":bprevious<CR>"; options.desc = "Previous buffer"; }
        { mode = "n"; key = "<leader>bd"; action = ":bdelete<CR>"; options.desc = "Delete buffer"; }
        { mode = "n"; key = "<Tab>"; action = ":bnext<CR>"; options.desc = "Next buffer"; }
        { mode = "n"; key = "<S-Tab>"; action = ":bprevious<CR>"; options.desc = "Previous buffer"; }
        { mode = "n"; key = "<leader>w"; action = ":w<CR>"; options.desc = "Save"; }
        { mode = "n"; key = "<leader>q"; action = ":q<CR>"; options.desc = "Quit"; }
        { mode = "n"; key = "<leader>Q"; action = ":qa<CR>"; options.desc = "Quit all"; }
        { mode = "n"; key = "<C-h>"; action = "<cmd>TmuxNavigateLeft<cr>"; options.desc = "Navigate left"; }
        { mode = "n"; key = "<C-j>"; action = "<cmd>TmuxNavigateDown<cr>"; options.desc = "Navigate down"; }
        { mode = "n"; key = "<C-k>"; action = "<cmd>TmuxNavigateUp<cr>"; options.desc = "Navigate up"; }
        { mode = "n"; key = "<C-l>"; action = "<cmd>TmuxNavigateRight<cr>"; options.desc = "Navigate right"; }
        { mode = "n"; key = "<C-Up>"; action = ":resize -2<CR>"; options.desc = "Decrease height"; }
        { mode = "n"; key = "<C-Down>"; action = ":resize +2<CR>"; options.desc = "Increase height"; }
        { mode = "n"; key = "<C-Left>"; action = ":vertical resize -2<CR>"; options.desc = "Decrease width"; }
        { mode = "n"; key = "<C-Right>"; action = ":vertical resize +2<CR>"; options.desc = "Increase width"; }
        { mode = "v"; key = "<"; action = "<gv"; options.desc = "Indent left"; }
        { mode = "v"; key = ">"; action = ">gv"; options.desc = "Indent right"; }
        { mode = "v"; key = "J"; action = ":m '>+1<CR>gv=gv"; options.desc = "Move text down"; }
        { mode = "v"; key = "K"; action = ":m '<-2<CR>gv=gv"; options.desc = "Move text up"; }
        { mode = "n"; key = "<leader>uw"; action = ":set wrap!<CR>"; options.desc = "Toggle line wrap"; }
        { mode = "n"; key = "<leader>ha"; action.__raw = ''function() require("harpoon"):list():add() end''; options.desc = "Add file"; }
        { mode = "n"; key = "<leader>hh"; action.__raw = ''function() require("harpoon").ui:toggle_quick_menu(require("harpoon"):list()) end''; options.desc = "Toggle menu"; }
        { mode = "n"; key = "<leader>h1"; action.__raw = ''function() require("harpoon"):list():select(1) end''; options.desc = "File 1"; }
        { mode = "n"; key = "<leader>h2"; action.__raw = ''function() require("harpoon"):list():select(2) end''; options.desc = "File 2"; }
        { mode = "n"; key = "<leader>h3"; action.__raw = ''function() require("harpoon"):list():select(3) end''; options.desc = "File 3"; }
        { mode = "n"; key = "<leader>h4"; action.__raw = ''function() require("harpoon"):list():select(4) end''; options.desc = "File 4"; }
        { mode = "n"; key = "<leader>hp"; action.__raw = ''function() require("harpoon"):list():prev() end''; options.desc = "Previous file"; }
        { mode = "n"; key = "<leader>hn"; action.__raw = ''function() require("harpoon"):list():next() end''; options.desc = "Next file"; }

        { mode = [ "x" "o" ]; key = "af"; action.__raw = ''function() require("nvim-treesitter-textobjects.select").select_textobject("@function.outer", "textobjects") end''; options.desc = "Outer function"; }
        { mode = [ "x" "o" ]; key = "if"; action.__raw = ''function() require("nvim-treesitter-textobjects.select").select_textobject("@function.inner", "textobjects") end''; options.desc = "Inner function"; }
        { mode = [ "x" "o" ]; key = "ac"; action.__raw = ''function() require("nvim-treesitter-textobjects.select").select_textobject("@class.outer", "textobjects") end''; options.desc = "Outer class"; }
        { mode = [ "x" "o" ]; key = "ic"; action.__raw = ''function() require("nvim-treesitter-textobjects.select").select_textobject("@class.inner", "textobjects") end''; options.desc = "Inner class"; }
        { mode = [ "x" "o" ]; key = "aa"; action.__raw = ''function() require("nvim-treesitter-textobjects.select").select_textobject("@parameter.outer", "textobjects") end''; options.desc = "Outer argument"; }
        { mode = [ "x" "o" ]; key = "ia"; action.__raw = ''function() require("nvim-treesitter-textobjects.select").select_textobject("@parameter.inner", "textobjects") end''; options.desc = "Inner argument"; }
      ];

      plugins = {
        nvim-tree = {
          enable = true;
          settings = {
            view.width = 30;
            filters.dotfiles = false;
            renderer.icons.show = {
              file = true;
              folder = true;
              folder_arrow = true;
              git = true;
            };
            hijack_directories = {
              enable = true;
              auto_open = true;
            };
          };
        };

        telescope = {
          enable = true;
          settings.defaults.file_ignore_patterns = [ "node_modules" ".git/" ];
          extensions.fzf-native.enable = true;
        };

        treesitter = {
          enable = true;
          settings = {
            highlight.enable = true;
            indent.enable = true;
          };
          grammarPackages = with pkgs.vimPlugins.nvim-treesitter.builtGrammars; [
            nix lua python javascript typescript rust bash json yaml markdown markdown_inline
            html css c cpp go ruby php toml asm sql vim regex latex bibtex
          ];
        };

        treesitter-context.enable = true;

        cmp = {
          enable = true;
          settings = {
            snippet.expand.__raw = ''
              function(args)
                require('luasnip').lsp_expand(args.body)
              end
            '';
            window = {
              completion.__raw = "require('cmp').config.window.bordered()";
              documentation.__raw = "require('cmp').config.window.bordered()";
            };
            mapping.__raw = ''
              require('cmp').mapping.preset.insert({
                ['<C-b>'] = require('cmp').mapping.scroll_docs(-4),
                ['<C-f>'] = require('cmp').mapping.scroll_docs(4),
                ['<C-Space>'] = require('cmp').mapping.complete(),
                ['<C-e>'] = require('cmp').mapping.abort(),
                ['<CR>'] = require('cmp').mapping.confirm({ select = true }),
                ['<Tab>'] = require('cmp').mapping(function(fallback)
                  if require('cmp').visible() then
                    require('cmp').select_next_item()
                  elseif require('luasnip').expand_or_jumpable() then
                    require('luasnip').expand_or_jump()
                  else
                    fallback()
                  end
                end, { 'i', 's' }),
                ['<S-Tab>'] = require('cmp').mapping(function(fallback)
                  if require('cmp').visible() then
                    require('cmp').select_prev_item()
                  elseif require('luasnip').jumpable(-1) then
                    require('luasnip').jump(-1)
                  else
                    fallback()
                  end
                end, { 'i', 's' }),
              })
            '';
            sources = [
              { name = "nvim_lsp"; }
              { name = "luasnip"; }
              { name = "buffer"; }
              { name = "path"; }
              { name = "vimtex"; }
            ];
          };
        };

        luasnip.enable = true;
        cmp-nvim-lsp.enable = true;
        cmp-buffer.enable = true;
        cmp-path.enable = true;
        cmp-cmdline.enable = true;
        cmp_luasnip.enable = true;
        cmp-vimtex.enable = true;

        vimtex = {
          enable = true;
          zathuraPackage = pkgs.zathura;
          texlivePackage = texlivePkg;
          settings = {
            view_method = "zathura";
            compiler_method = "latexmk";
            quickfix_mode = 0;
            compiler_latexmk = {
              aux_dir = "build";
              out_dir = "build";
              executable = "${vimtexLatexmkWrapper}/bin/vimtex-latexmk";
            };
          };
        };

        lualine = {
          enable = true;
          settings.options = {
            theme = nvimLualineTheme;
            component_separators = { left = "|"; right = "|"; };
            section_separators = { left = " "; right = " "; };
          };
        };

        bufferline = {
          enable = true;
          settings.options = {
            diagnostics = "nvim_lsp";
            offsets = [
              {
                filetype = "NvimTree";
                text = "File Explorer";
                highlight = "Directory";
                separator = true;
              }
            ];
            separator_style = "slant";
          };
        };

        grug-far = {
          enable = true;
          settings.engine = "ripgrep";
        };

        noice = {
          enable = true;
          settings = {
            lsp.override = {
              "vim.lsp.util.convert_input_to_markdown_lines" = true;
              "vim.lsp.util.stylize_markdown" = true;
              "cmp.entry.get_documentation" = true;
            };
            presets = {
              bottom_search = true;
              command_palette = true;
              long_message_to_split = true;
              lsp_doc_border = true;
            };
          };
        };

        indent-blankline = {
          enable = true;
          settings = {
            indent.char = "|";
            scope = {
              enabled = true;
              show_start = false;
              show_end = false;
            };
          };
        };

        gitsigns = {
          enable = true;
          settings.signs = {
            add.text = "+";
            change.text = "~";
            delete.text = "_";
            topdelete.text = "-";
            changedelete.text = "~";
          };
        };

        fugitive.enable = true;

        neogit = {
          enable = true;
          settings = {
            kind = "tab";
            integrations.diffview = true;
          };
        };

        diffview.enable = true;

        toggleterm = {
          enable = true;
          settings = {
            size = 15;
            direction = "float";
            shade_terminals = true;
            open_mapping = ''"<c-t>"'';
          };
        };

        harpoon = {
          enable = true;
          enableTelescope = true;
        };

        comment.enable = true;
        nix.enable = true;

        which-key = {
          enable = true;
          settings = {
            preset = "modern";
            delay = 500;
            win.border = "rounded";
            icons = {
              breadcrumb = "»";
              separator = "➜";
              group = "+";
            };
            spec = [
              { __unkeyed-1 = "<leader>f"; group = "Find"; }
              { __unkeyed-1 = "<leader>b"; group = "Buffer"; }
              { __unkeyed-1 = "<leader>c"; group = "Code"; }
              { __unkeyed-1 = "<leader>g"; group = "Git"; }
              { __unkeyed-1 = "<leader>t"; group = "Trouble"; }
              { __unkeyed-1 = "<leader>e"; group = "Explorer"; }
              { __unkeyed-1 = "<leader>h"; group = "Harpoon"; }
              { __unkeyed-1 = "<leader>s"; group = "Search/Replace"; }
            ];
          };
        };

        nvim-autopairs = {
          enable = true;
          settings = {
            check_ts = true;
            ts_config = {
              lua = [ "string" ];
              javascript = [ "string" "template_string" ];
            };
            disable_filetype = [ "TelescopePrompt" ];
            fast_wrap = {
              map = "<M-e>";
              chars = [ "{" "[" "(" "\"" "'" ];
              pattern.__raw = ''[=[[%'%"%>%]%)%}%,]]=]'';
              end_key = "$";
              keys = "qwertyuiopzxcvbnmasdfghjkl";
              check_comma = true;
              highlight = "Search";
              highlight_grey = "Comment";
            };
          };
        };

        trouble = {
          enable = true;
          settings = {
            auto_close = false;
            auto_preview = true;
            focus = false;
          };
        };

        todo-comments = {
          enable = true;
          settings = {
            signs = true;
            sign_priority = 8;
            keywords = {
              FIX = { icon = " "; color = "error"; alt = [ "FIXME" "BUG" "FIXIT" "ISSUE" ]; };
              TODO = { icon = " "; color = "info"; };
              HACK = { icon = " "; color = "warning"; };
              WARN = { icon = " "; color = "warning"; alt = [ "WARNING" "XXX" ]; };
              PERF = { icon = " "; alt = [ "OPTIM" "PERFORMANCE" "OPTIMIZE" ]; };
              NOTE = { icon = " "; color = "hint"; alt = [ "INFO" ]; };
              TEST = { icon = "⏲ "; color = "test"; alt = [ "TESTING" "PASSED" "FAILED" ]; };
            };
            highlight = {
              multiline = true;
              multiline_pattern = "^.";
              multiline_context = 10;
              before = "";
              keyword = "wide";
              after = "fg";
              comments_only = true;
              max_line_len = 400;
            };
            colors = {
              error = [ "DiagnosticError" "ErrorMsg" "#DC2626" ];
              warning = [ "DiagnosticWarn" "WarningMsg" "#FBBF24" ];
              info = [ "DiagnosticInfo" "#2563EB" ];
              hint = [ "DiagnosticHint" "#10B981" ];
              default = [ "Identifier" "#7C3AED" ];
              test = [ "Identifier" "#FF00FF" ];
            };
          };
        };

        nvim-surround.enable = true;
        web-devicons.enable = true;
        tmux-navigator.enable = true;

        colorizer = {
          enable = true;
          settings = {
            filetypes = {
              __unkeyed-1 = "css";
              __unkeyed-2 = "scss";
              __unkeyed-3 = "html";
              __unkeyed-4 = "javascript";
              __unkeyed-5 = "typescript";
              __unkeyed-6 = "jsx";
              __unkeyed-7 = "tsx";
            };
            user_default_options = {
              RGB = true;
              RRGGBB = true;
              names = false;
              RRGGBBAA = true;
              AARRGGBB = true;
              rgb_fn = true;
              hsl_fn = true;
              css = true;
              css_fn = true;
              mode = "background";
              tailwind = true;
              virtualtext = "■";
            };
          };
        };

        lsp = {
          enable = true;
          servers = {
            nixd.enable = true;
            lua_ls = {
              enable = true;
              settings.Lua = {
                diagnostics.globals = [ "vim" ];
                workspace.checkThirdParty = false;
                telemetry.enable = false;
              };
            };
            pyright.enable = true;
            ts_ls.enable = true;
            rust_analyzer = {
              enable = true;
              installCargo = false;
              installRustc = false;
              settings."rust-analyzer".check.command = "clippy";
            };
            clangd = {
              enable = true;
              cmd = [
                "clangd"
                "--background-index"
                "--query-driver=/usr/bin/*,/usr/local/bin/*,/opt/**/bin/*,${config.home.homeDirectory}/.opt/**/bin/*"
              ];
            };
            bashls.enable = true;
            jsonls.enable = true;
            yamlls.enable = true;
            html.enable = true;
            cssls.enable = true;
            dockerls.enable = true;
            gopls.enable = true;
            solargraph.enable = true;
            phpactor.enable = true;
            taplo.enable = true;
            asm_lsp.enable = true;
            sqls.enable = true;
            texlab.enable = true;
          };
        };

        lsp-signature.enable = true;

        conform-nvim = {
          enable = true;
          settings = {
            formatters_by_ft = {
              nix = [ "nixfmt" ];
              lua = [ "stylua" ];
              python = [ "black" ];
              sh = [ "shfmt" ];
              json = [ "prettier" ];
              yaml = [ "prettier" ];
              markdown = [ "prettier" ];
            };
            format_on_save = {
              lsp_format = "fallback";
              timeout_ms = 2000;
            };
          };
        };

        lint = {
          enable = true;
          lintersByFt = {
            python = [ "ruff" ];
            javascript = [ "eslint_d" ];
            typescript = [ "eslint_d" ];
            sh = [ "shellcheck" ];
            dockerfile = [ "hadolint" ];
          };
        };

        treesitter-textobjects = {
          enable = true;
          settings = {
            enable = true;
            lookahead = true;
          };
        };

        illuminate = {
          enable = true;
          autoLoad = true;
          settings = {
            delay = 200;
            providers = [ "lsp" "treesitter" "regex" ];
          };
        };

        render-markdown = {
          enable = true;
          autoLoad = true;
        };
      };
    };

    xdg.desktopEntries.spf-nvim-markdown = {
      name = "Neovim (Markdown)";
      exec = "kitty --class nvim-markdown nvim %F";
      terminal = false;
      type = "Application";
      categories = [ "Utility" "TextEditor" ];
      mimeType = [ "text/markdown" "text/x-markdown" ];
    };

    xdg.mimeApps = {
      enable = true;
      defaultApplications = {
        "text/markdown" = "spf-nvim-markdown.desktop";
        "text/x-markdown" = "spf-nvim-markdown.desktop";
      };
    };
  };
}
