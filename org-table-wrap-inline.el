;;; org-table-wrap-inline.el --- Experimental inline wrapped-cell editing -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Opt-in prototype for editing the actual Org source under a wrapped display.
;; Typing and source-wise movement work.  Visual vertical movement, mouse
;; targeting, selection painting, and full display lifecycle support are still
;; under development.  The existing reveal-on-enter mode remains available.

;;; Code:
(require 'cl-lib)
(require 'org-table-wrap-layout)

(defvar org-table-wrap-inline-mode)
(defvar-local org-table-wrap-inline--tables nil)
(defvar-local org-table-wrap-inline--dirty nil)
(defvar-local org-table-wrap-inline--enabled nil)
(defvar-local org-table-wrap-inline--restore-wrap nil)
(defvar-local org-table-wrap-inline--window-width nil)
(defvar-local org-table-wrap-inline--truncate-state nil)

(cl-defstruct (org-table-wrap-inline--table
               (:constructor org-table-wrap-inline--make-table))
  begin end overlays pieces layout)

(defun org-table-wrap-inline--dispose (table)
  "Release TABLE's overlay and tracking markers."
  (mapc #'delete-overlay (org-table-wrap-inline--table-pieces table))
  (dolist (entry (org-table-wrap-inline--table-overlays table))
    (delete-overlay (car entry)))
  (set-marker (org-table-wrap-inline--table-begin table) nil)
  (set-marker (org-table-wrap-inline--table-end table) nil))

(defun org-table-wrap-inline--width-key ()
  "Return the selected display window's body width, or nil when undisplayed."
  (when-let* ((win (get-buffer-window (current-buffer))))
    (window-body-width win)))

(defun org-table-wrap-inline--find-previous (beg end tables)
  "Find a table in TABLES whose live bounds overlap BEG..END."
  (cl-find-if
   (lambda (table)
     (let ((old-beg (marker-position (org-table-wrap-inline--table-begin table)))
           (old-end (marker-position (org-table-wrap-inline--table-end table))))
       (and old-beg old-end (< beg old-end) (< old-beg end))))
   tables))

(defun org-table-wrap-inline--refresh (&optional reflow)
  "Rebuild layouts after source edits, retaining widths unless REFLOW."
  (let ((remaining org-table-wrap-inline--tables)
        tables)
    (dolist (bounds (org-table-wrap--find-tables))
      (let* ((beg (car bounds))
             (end (cadr bounds))
             (previous (org-table-wrap-inline--find-previous beg end remaining))
             (widths (and previous (not reflow)
                          (org-table-wrap-layout-widths
                           (org-table-wrap-inline--table-layout previous))))
             (layout (org-table-wrap-layout-build
                      beg end (org-table-wrap--available-width beg) widths)))
        (when previous
          (setq remaining (delq previous remaining)))
        (cond
         (layout
          (let ((table (or previous
                           (org-table-wrap-inline--make-table
                            :begin (copy-marker beg)
                            :end (copy-marker end t)))))
            (set-marker (org-table-wrap-inline--table-begin table) beg)
            (set-marker (org-table-wrap-inline--table-end table) end)
            (mapc #'delete-overlay (org-table-wrap-inline--table-pieces table))
            (setf (org-table-wrap-inline--table-pieces table) nil)
            (dolist (entry (org-table-wrap-inline--table-overlays table))
              (delete-overlay (car entry)))
            (setf (org-table-wrap-inline--table-overlays table)
                  (mapcar (lambda (row)
                            (let ((ov (make-overlay (plist-get row :begin)
                                                    (plist-get row :end))))
                              (overlay-put ov 'org-table-wrap-inline t)
                              (cons ov row)))
                          (org-table-wrap-layout-rows layout)))
            (setf (org-table-wrap-inline--table-layout table) layout)
            (push table tables)))
         (previous (org-table-wrap-inline--dispose previous)))))
    (mapc #'org-table-wrap-inline--dispose remaining)
    (setq org-table-wrap-inline--tables (nreverse tables)
          org-table-wrap-inline--window-width (org-table-wrap-inline--width-key)
          org-table-wrap-inline--dirty nil)))

(defun org-table-wrap-inline--table-overlay (table)
  "Return TABLE's first source-row overlay, for inspecting the prototype."
  (caar (org-table-wrap-inline--table-overlays table)))

(defun org-table-wrap-inline--piece (beg end text side)
  "Replace BEG..END with TEXT, using SIDE at an empty source boundary."
  (let ((ov (make-overlay beg end)))
    (overlay-put ov 'org-table-wrap-inline t)
    (overlay-put ov 'priority 10)
    (overlay-put ov (if (= beg end) side 'display) text)
    ov))

(defun org-table-wrap-inline--display ()
  "Render wrapped rows while leaving the actual character at point visible.
The active row is split into a virtual prefix, the real source character,
and a virtual suffix.  Emacs can place its cursor on an actual source glyph
without relying on cursor hints inside a long replacement string."
  (dolist (table org-table-wrap-inline--tables)
    (mapc #'delete-overlay (org-table-wrap-inline--table-pieces table))
    (setf (org-table-wrap-inline--table-pieces table) nil)
    (let ((layout (org-table-wrap-inline--table-layout table)))
      (dolist (entry (org-table-wrap-inline--table-overlays table))
        (let* ((overlay (car entry))
               (row (cdr entry))
               (beg (plist-get row :begin))
               (end (plist-get row :end))
               (text (plist-get row :text)))
          (if (not (and (<= beg (point)) (< (point) end)))
              (overlay-put overlay 'display text)
            (let* ((index (max 0 (min (1- (length text))
                                      (- (org-table-wrap-layout-display-position layout (point))
                                         (plist-get row :offset)))))
                   (glyph (substring text index (1+ index)))
                   (pieces
                    (list
                     (org-table-wrap-inline--piece
                      beg (point) (substring text 0 index) 'before-string)
                     (org-table-wrap-inline--piece
                      (1+ (point)) end (substring text (1+ index)) 'after-string))))
              (overlay-put overlay 'display nil)
              ;; Generated padding and delimiters may not have a matching
              ;; source character.  A one-character replacement anchors the
              ;; cursor at the exact source position in that boundary case.
              (unless (eq (char-after) (aref glyph 0))
                (push (org-table-wrap-inline--piece
                       (point) (1+ (point)) glyph 'before-string) pieces))
              (setf (org-table-wrap-inline--table-pieces table) pieces)
              (setq disable-point-adjustment t))))))))

(defun org-table-wrap-inline--changed (&rest _)
  "Mark source layouts dirty without interfering with the current edit."
  (setq org-table-wrap-inline--dirty t))

(defun org-table-wrap-inline--post-command ()
  "Update changed source and the cursor without reallocating column widths."
  (when org-table-wrap-inline-mode
    (let ((resized (not (equal org-table-wrap-inline--window-width
                               (org-table-wrap-inline--width-key)))))
      (when (or org-table-wrap-inline--dirty resized)
        (org-table-wrap-inline--refresh resized)))
    (org-table-wrap-inline--display)))

;;;###autoload
(defun org-table-wrap-inline-reflow ()
  "Recompute column widths in the experimental inline editing view."
  (interactive)
  (unless org-table-wrap-inline-mode
    (user-error "Enable org-table-wrap-inline-mode first"))
  (org-table-wrap-inline--refresh t)
  (org-table-wrap-inline--display))

(defun org-table-wrap-inline--cleanup (&optional restore)
  "Remove the inline view, optionally RESTORE the prior read-only mode."
  (remove-hook 'after-change-functions #'org-table-wrap-inline--changed t)
  (remove-hook 'post-command-hook #'org-table-wrap-inline--post-command t)
  (remove-hook 'kill-buffer-hook #'org-table-wrap-inline--abandon t)
  (remove-hook 'change-major-mode-hook #'org-table-wrap-inline--abandon t)
  (mapc #'org-table-wrap-inline--dispose org-table-wrap-inline--tables)
  (when org-table-wrap-inline--enabled
    (if (car org-table-wrap-inline--truncate-state)
        (setq-local truncate-lines (cdr org-table-wrap-inline--truncate-state))
      (kill-local-variable 'truncate-lines)))
  (setq org-table-wrap-inline--tables nil
        org-table-wrap-inline--dirty nil
        org-table-wrap-inline--truncate-state nil
        org-table-wrap-inline--enabled nil)
  (let ((previous org-table-wrap-inline--restore-wrap))
    (setq org-table-wrap-inline--restore-wrap nil)
    (when (and restore previous (derived-mode-p 'org-mode))
      (org-table-wrap-mode 1))))

(defun org-table-wrap-inline--abandon ()
  "Release resources when this buffer is killed or changes major mode."
  (org-table-wrap-inline--cleanup)
  (setq org-table-wrap-inline-mode nil))

;;;###autoload
(define-minor-mode org-table-wrap-inline-mode
  "Experimentally edit actual Org source inside visually wrapped cells.
Column widths remain fixed while typing and rows grow as needed.
Use `org-table-wrap-inline-reflow' to recompute widths explicitly.
Visual vertical navigation, mouse targeting, and selection display are
not yet supported; source-wise editing and Org cell commands operate
on the original text.  This mode is opt-in and buffer-local."
  :lighter " OTW-Edit"
  :group 'org-table-wrap
  (if org-table-wrap-inline-mode
      (progn
        (unless (derived-mode-p 'org-mode)
          (setq org-table-wrap-inline-mode nil)
          (user-error "Inline table editing requires Org mode"))
        (unless org-table-wrap-inline--enabled
          (setq org-table-wrap-inline--restore-wrap org-table-wrap-mode
                org-table-wrap-inline--truncate-state
                (cons (local-variable-p 'truncate-lines) truncate-lines)
                org-table-wrap-inline--enabled t)
          ;; Emacs cannot honor cursor positions on visual continuation
          ;; lines of a replacement string while line truncation is active.
          (setq-local truncate-lines nil)
          (when org-table-wrap-mode (org-table-wrap-mode -1))
          (add-hook 'after-change-functions #'org-table-wrap-inline--changed nil t)
          (add-hook 'post-command-hook #'org-table-wrap-inline--post-command nil t)
          (add-hook 'kill-buffer-hook #'org-table-wrap-inline--abandon nil t)
          (add-hook 'change-major-mode-hook #'org-table-wrap-inline--abandon nil t))
        (condition-case err
            (progn
              (org-table-wrap-inline--refresh)
              (org-table-wrap-inline--display))
          (error
           (setq org-table-wrap-inline-mode nil)
           (org-table-wrap-inline--cleanup t)
           (signal (car err) (cdr err)))))
    (org-table-wrap-inline--cleanup t)))

(provide 'org-table-wrap-inline)
;;; org-table-wrap-inline.el ends here
