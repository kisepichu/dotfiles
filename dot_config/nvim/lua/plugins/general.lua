-- mini.ai (LazyVim default): extend the `(` / `)` text objects so they also
-- match full-width parens （）. This lets `da(` / `di(` work in Japanese prose
-- and Markdown docs where 全角括弧 are common.
--
-- Spec is a single composed pattern whose one step lists two alternatives
-- (mini.ai flattens each via cartesian product):
--   * balanced ASCII `()`  -> { '%b()', '^.().*().$' }
--   * non-balanced full-width `（）` (multibyte, so `%b` cannot be used)
local mini_ai = {
  "nvim-mini/mini.ai",
  opts = function(_, opts)
    local ai = require("mini.ai")
    local paren = {
      {
        ai.gen_spec.pair("(", ")", { type = "balanced" }),
        ai.gen_spec.pair("（", "）", { type = "non-balanced" }),
      },
    }
    opts.custom_textobjects = opts.custom_textobjects or {}
    opts.custom_textobjects["("] = paren
    opts.custom_textobjects[")"] = paren
  end,
}

-- SKK-JISYO.L (EUC-JP) from the OS: apt's skkdic (dev containers), skkDictionaries.l
-- linked into the system profile on NixOS (environment.pathsToLink "/share/skk").
local function skk_global_dictionaries()
  for _, path in ipairs({
    "/usr/share/skk/SKK-JISYO.L",
    "/run/current-system/sw/share/skk/SKK-JISYO.L",
  }) do
    if vim.fn.filereadable(path) == 1 then
      return { { path, "euc-jp" } }
    end
  end
  return {}
end

if vim.g.started_by_firenvim then
  return {
    mini_ai,
    {
      "catppuccin/nvim",
      name = "catppuccin",
      priority = 1000,
      lazy = false,
      config = function()
        require("catppuccin").setup({
          flavour = "macchiato",
        })
        vim.cmd.colorscheme("catppuccin")
      end,
    },
    "skanehira/jumpcursor.vim",
    {
      "kylechui/nvim-surround",
      version = "^3.0.0", -- Use for stability; omit to use `main` branch for the latest features
      config = function()
        require("nvim-surround").setup({
          -- Configuration here, or leave empty to use defaults
        })
      end,
    },
    "vim-denops/denops.vim",
    "Shougo/ddc.vim",
    {
      "vim-skk/skkeleton",
      dependencies = { "vim-denops/denops.vim", "Shougo/ddc.vim" },
      config = function()
        vim.fn["skkeleton#config"]({
          globalDictionaries = skk_global_dictionaries(),
          userDictionary = vim.fn.stdpath("data") .. "/.skkeleton/user.dict",
          eggLikeNewline = true,
          registerConvertResult = true,
        })

        vim.fn["skkeleton#register_keymap"]("input", "<Space>", "henkanFirst")
        vim.fn["skkeleton#register_keymap"]("henkan", "<Space>", "henkanForward")
        vim.fn["skkeleton#register_keymap"]("henkan", "<CR>", "kakutei")
        vim.fn["skkeleton#register_keymap"]("henkan", "<C-g>", "cancel")
      end,
    },
    { "delphinus/skkeleton_indicator.nvim", opts = {} },
    "y3owk1n/undo-glow.nvim",
    { "glacambre/firenvim", build = ":call firenvim#install(0)" },
  }
end

return {
  mini_ai,
  {
    "catppuccin/nvim",
    name = "catppuccin",
    priority = 1000,
    lazy = false,
    config = function()
      require("catppuccin").setup({
        flavour = "macchiato",
        -- Diff groups that the diffview diff_buf_win_enter hook maps per side:
        -- the changed text inside a changed line (DiffAdd/DiffDelete tint is
        -- 18%), and no highlight for the unchanged rest of that line. Not named
        -- DiffText*: Neovim 0.12 has a built-in DiffTextAdd.
        custom_highlights = function(colors)
          local U = require("catppuccin.utils.colors")
          return {
            DiffChangeNone = {},
            DiffInlineAdd = { bg = U.darken(colors.green, 0.40, colors.base) },
            DiffInlineDelete = { bg = U.darken(colors.red, 0.40, colors.base) },
          }
        end,
      })
      vim.cmd.colorscheme("catppuccin")
    end,
  },
  {
    "kylechui/nvim-surround",
    version = "^3.0.0", -- Use for stability; omit to use `main` branch for the latest features
    -- event = "VeryLazy",
    config = function()
      require("nvim-surround").setup({
        -- Configuration here, or leave empty to use defaults
      })
    end,
  },
  "dominikduda/vim_current_word", -- highlight current word
  "jghauser/mkdir.nvim", -- mkdir -p
  {
    "nacro90/numb.nvim", -- preview the line before :num
    config = function()
      require("numb").setup({})
    end,
  },
  "nvim-tree/nvim-web-devicons",
  "nvim-lua/plenary.nvim",
  {
    "ysmb-wtsg/in-and-out.nvim",
    keys = {
      {
        "<C-CR>",
        function()
          require("in-and-out").in_and_out()
        end,
        mode = "i",
      },
    },
    opts = {},
  },
  "vim-denops/denops.vim",
  "Shougo/ddc.vim",
  "skanehira/jumpcursor.vim",
  -- "cohama/lexima.vim",
  -- "windwp/nvim-ts-autotag",
  "tpope/vim-fugitive",
  "lewis6991/gitsigns.nvim",
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        phpactor = {
          root_dir = function(bufnr, on_dir)
            -- Diffview index buffers are editable but phpactor cannot handle their URI.
            if vim.uri_from_bufnr(bufnr):match("^diffview:") then
              return
            end
            on_dir(vim.fs.root(bufnr, vim.lsp.config.phpactor.root_markers))
          end,
        },
      },
    },
  },
  "lukas-reineke/lsp-format.nvim",
  "lambdalisue/vim-kensaku",
  "lambdalisue/vim-kensaku-search",
  "yuki-yano/fuzzy-motion.vim",
  {
    "vim-skk/skkeleton",
    dependencies = { "vim-denops/denops.vim", "Shougo/ddc.vim" },
    config = function()
      vim.fn["skkeleton#config"]({
        globalDictionaries = skk_global_dictionaries(),
        userDictionary = vim.fn.stdpath("data") .. "/.skkeleton/user.dict",
        eggLikeNewline = true,
        registerConvertResult = true,
      })

      vim.fn["skkeleton#register_keymap"]("input", "<Space>", "henkanFirst")
      vim.fn["skkeleton#register_keymap"]("henkan", "<Space>", "henkanForward")
      vim.fn["skkeleton#register_keymap"]("henkan", "<CR>", "kakutei")
      vim.fn["skkeleton#register_keymap"]("henkan", "<C-g>", "cancel")
    end,
    --
  },
  {
    "rmagatti/auto-session",
    config = function()
      require("auto-session").setup({
        auto_restore_enabled = true,
        auto_save_enabled = true,
      })
    end,
  },
  { "delphinus/skkeleton_indicator.nvim", opts = {} },
  "haya14busa/vim-edgemotion",
  "haya14busa/vim-asterisk",
  "nvim-lualine/lualine.nvim",
  "SmiteshP/nvim-navic",
  "pnx/lualine-lsp-status",
  "akinsho/bufferline.nvim",
  "rcarriga/nvim-notify",
  "j-hui/fidget.nvim",
  "matsui54/denops-popup-preview.vim",
  "matsui54/denops-signature_help",
  "shellRaining/hlchunk.nvim",
  "rafamadriz/friendly-snippets",
  "unblevable/quick-scope",
  "m-demare/hlargs.nvim",
  "chentoast/marks.nvim",
  "andersevenrud/nvim_context_vt",
  "y3owk1n/undo-glow.nvim",
  "emmanueltouzery/key-menu.nvim",
  "kevinhwang91/nvim-ufo",
  { "glacambre/firenvim", build = ":call firenvim#install(0)" },
  "tacroe/unite-mark",
  "djoshea/vim-autoread",
  {
    -- <leader>gd: local changes (working tree + staged) / close the view.
    -- <leader>gD: PR-style diff. merge-base(<base>, HEAD) vs local files;
    -- --imply-local keeps the right side editable with LSP attached.
    "sindrets/diffview.nvim",
    cmd = { "DiffviewOpen", "DiffviewFileHistory" },
    opts = {
      hooks = {
        -- git diff style 2-way diffs: what only the old side (a) has is red,
        -- what only the new side (b) has is green. Vim's DiffAdd means "line only
        -- in this window", so on a it marks deleted lines and becomes DiffDelete.
        -- In a changed line only the changed text is highlighted, both replaced
        -- (DiffText) and one-side-only (DiffTextAdd, diffopt inline:char) text,
        -- and the rest keeps the normal background instead of the faint blue
        -- DiffChange. Unlisted groups fall back to the global ones.
        diff_buf_win_enter = function(_, _, ctx)
          if not ctx.layout_name:match("^diff2") then
            return
          end
          if ctx.symbol == "a" then
            vim.opt_local.winhighlight = {
              DiffAdd = "DiffDelete",
              DiffChange = "DiffChangeNone",
              DiffText = "DiffInlineDelete",
              DiffTextAdd = "DiffInlineDelete",
            }
          else
            vim.opt_local.winhighlight = {
              DiffChange = "DiffChangeNone",
              DiffText = "DiffInlineAdd",
              DiffTextAdd = "DiffInlineAdd",
            }
          end
        end,
      },
      keymaps = {
        file_panel = {
          -- <CR> keeps the default (cursor stays in the file panel). l opens the
          -- entry and moves to the left side of its diff, like l in neo-tree.
          {
            "n",
            "l",
            function()
              local view = require("diffview.lib").get_current_view()
              local item = view and view.panel:get_item_at_cursor()
              if not item then
                return
              end
              if type(item.collapsed) == "boolean" then
                view.panel:toggle_item_fold(item)
                return
              end
              local async = require("diffview.async")
              async.void(function()
                async.await(view:set_file(item, false))
                -- diff1_plain (merge tool layout cycle) has no left window.
                local win = view.cur_layout.a or view.cur_layout:get_main_win()
                win:focus()
              end)()
            end,
            { desc = "Open the diff for the selected entry and focus its left side" },
          },
        },
      },
    },
    keys = {
      {
        "<leader>gd",
        function()
          if require("diffview.lib").get_current_view() then
            vim.cmd.DiffviewClose()
          else
            vim.cmd.DiffviewOpen()
          end
        end,
        desc = "Diffview Local Changes (toggle)",
      },
      {
        "<leader>gD",
        function()
          local default =
            vim.trim(vim.fn.system({ "git", "symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD" }))
          if vim.v.shell_error ~= 0 then
            default = ""
          end
          vim.ui.input({ prompt = "Diff HEAD against merge base of: ", default = default }, function(base)
            if base and base ~= "" then
              vim.cmd.DiffviewOpen({ args = { base .. "...HEAD", "--imply-local" } })
            end
          end)
        end,
        desc = "Diffview Branch vs Base (PR)",
      },
    },
  },
  {
    "rmagatti/goto-preview",
    dependencies = { "rmagatti/logger.nvim" },
    event = "BufEnter",
    config = function()
      require("goto-preview").setup({
        default_mappings = true,
      })
    end,
  },
  {
    "wakatime/vim-wakatime",
    lazy = false,
    config = function()
      require("wakatime").setup({
        plugin_name = "vim-wakatime",
      })
    end,
  },
}
