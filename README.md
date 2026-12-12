# `org-table-wrap`: Visual word-wrapping for Org tables

Org mode tables are plain-text constructs where every cell must fit on a single line. When a table has many columns or long cell content, it overflows the window and forces horizontal scrolling. `org-table-wrap` fixes this by rendering overflowing tables with word-wrapped cells using overlays — the buffer text is never modified.

The wrapped rendering uses Unicode box-drawing characters by default. Set `org-table-wrap-use-unicode` to `nil` for native Org table styling: `|` edges, `-` rules joined with `+`, and only the horizontal rules already present in your table. It follows the same reveal-on-enter pattern as `org-appear`: when point enters a wrapped table, the overlay is removed for normal editing; when point leaves, re-wrapping is deferred to an idle timer so the movement hook stays lightweight. Tables are automatically re-wrapped on window resize.

Column widths are allocated proportionally based on content, with a two-phase fitting approach: first a character-based allocation, then a pixel-accurate measurement pass that handles variable-width fonts, display scaling, and `org-indent-mode` prefix overhead.

## Installation

Requires Emacs 29.1+ and Org 9.6+.

### package-vc (built-in since Emacs 30)

```emacs-lisp
(use-package org-table-wrap
  :vc (:url "https://github.com/benthamite/org-table-wrap"))
```

### Elpaca

```emacs-lisp
(use-package org-table-wrap
  :ensure (:host github :repo "benthamite/org-table-wrap"))
```

### straight.el

```emacs-lisp
(use-package org-table-wrap
  :straight (:host github :repo "benthamite/org-table-wrap"))
```

## Quick start

Enable `org-table-wrap` globally for all Org buffers:

```emacs-lisp
(global-org-table-wrap-mode 1)
```

Or enable it per-buffer:

```emacs-lisp
(add-hook 'org-mode-hook #'org-table-wrap-mode)
```

Open any Org file with a wide table and it will be automatically wrapped to fit the window. Move point into the table to edit it normally.

## Experimental inline editing

The `inline-editing` branch includes an opt-in prototype for typing directly
inside wrapped cells in the original Org buffer:

```emacs-lisp
(require 'org-table-wrap-inline)
(org-table-wrap-inline-mode 1)
```

Column widths stay fixed while typing, and rows grow or shrink with their cell
contents. `M-x org-table-wrap-inline-reflow` recomputes widths explicitly. A
window-width change also triggers reflow on the next command. The view uses your
existing Unicode and padding settings; set `org-table-wrap-use-unicode` to `nil`
for native Org styling.

This prototype supports editing the source with normal typing, source-wise
movement, deletion, kill/yank, and undo. Visual up/down movement, mouse targeting,
selection highlighting, and multiple-window/font behavior still need work.
Mapping for generated padding uses the closest source character. Start with
plain-text cells and a monospaced font. The mode temporarily replaces the usual
reveal-on-enter view in this buffer and disables line truncation so Emacs can
paint the cursor on continuation lines. Both settings are restored when disabled.

Run `make test` for the layout/editing regressions and
`make test-inline-interactive` for real command-loop checks in graphical and
terminal Emacs. The interactive runner needs Python 3 and `xvfb-run`.

## Documentation

For a comprehensive description of all user options, commands, and functions, see the [manual](https://stafforini.com/notes/org-table-wrap/).

## License

`org-table-wrap` is licensed under the GPL-3.0. See [LICENSE](LICENSE) for details.
