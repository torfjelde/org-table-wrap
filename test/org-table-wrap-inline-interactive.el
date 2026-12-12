;;; org-table-wrap-inline-interactive.el --- Real command-loop smoke checks -*- lexical-binding: t; -*-

(setq load-prefer-newer t)
(require 'org-table-wrap-inline)
(require 'cl-lib)

(defvar org-table-wrap-inline-interactive--checks nil)
(defvar org-table-wrap-inline-interactive--steps nil)

(defun org-table-wrap-inline-interactive--check (value label)
  "Require VALUE and record LABEL."
  (unless value (error "Failed: %s" label))
  (push label org-table-wrap-inline-interactive--checks))

(defun org-table-wrap-inline-interactive--finish ()
  "Record successful command-loop checks and exit the isolated test Emacs."
  (org-table-wrap-inline-interactive--check
   (not truncate-lines) "line truncation remains disabled after native Org commands")
  (org-table-wrap-inline--post-command)
  (when-let* ((path (getenv "OTW_INLINE_SCREENSHOT")))
    (redisplay t)
    (call-process "import" nil nil nil "-window" "root" path))
  (let ((overlays (mapcar #'car (org-table-wrap-inline--table-overlays
                                 (car org-table-wrap-inline--tables)))))
    (org-table-wrap-inline-mode -1)
    (org-table-wrap-inline-interactive--check
     (cl-every (lambda (ov) (not (overlay-buffer ov))) overlays)
     "disabling releases every editing overlay"))
  (with-temp-file (getenv "OTW_INLINE_RESULT")
    (insert (format "PASS: %s real command-loop checks (%s)\n"
                    (length org-table-wrap-inline-interactive--checks)
                    (if (display-graphic-p) "GUI" "terminal")))
    (dolist (check (reverse org-table-wrap-inline-interactive--checks))
      (insert check "\n")))
  (kill-emacs 0))

(defun org-table-wrap-inline-interactive--advance ()
  "Check the last operation, then feed actual events to the outer command loop."
  (interactive)
  (condition-case err
      (progn
        (funcall (cdr (pop org-table-wrap-inline-interactive--steps)))
        (if-let* ((next (car org-table-wrap-inline-interactive--steps)))
            (setq unread-command-events
                  (append (listify-key-sequence (car next)) '(f24)))
          (org-table-wrap-inline-interactive--finish)))
    (error
     (with-temp-file (getenv "OTW_INLINE_RESULT")
       (insert "FAIL: " (error-message-string err) "\n"))
     (kill-emacs 1))))

(switch-to-buffer "*Inline Org table editing*")
(org-mode)
(setq-local org-table-wrap-use-unicode nil)
(buffer-enable-undo)
(insert "Inline editing prototype\n\n| alpha beta gamma delta | one two three four |\n|---+---|\n| epsilon | five |\n\nTyping edits the original Org source.\n")
(goto-char (point-min))
;; Keep the fixture narrow even on a large graphical or terminal frame.
(fset 'org-table-wrap--available-width (lambda (&optional _) 34))
(org-table-wrap-inline-mode 1)
(search-forward "gamma")
(backward-char 4)
(org-table-wrap-inline--post-command)
(use-local-map (copy-keymap (current-local-map)))
(local-set-key [f24] #'org-table-wrap-inline-interactive--advance)

(let* ((start (point))
       (table (car org-table-wrap-inline--tables))
       (layout (org-table-wrap-inline--table-layout table))
       (widths (copy-sequence (org-table-wrap-layout-widths layout)))
       (lines (length (split-string (org-table-wrap-layout-text layout) "\n")))
       (source-rows (org-table-wrap--parse-table
                     (org-table-wrap-layout-begin layout)
                     (org-table-wrap-layout-end layout)))
       (source (buffer-substring-no-properties (point-min) (point-max)))
       insert-pos region-start)
  (setq org-table-wrap-inline-interactive--steps
        (list
         (cons "" (lambda ()
                    (org-table-wrap-inline-interactive--check
                     (not truncate-lines) "line wrapping permits the real cursor on continuation glyphs")
                    (org-table-wrap-inline-interactive--check
                     (> (cl-count ?\n (substring (org-table-wrap-layout-text layout)
                                                 0 (org-table-wrap-layout-display-position layout start))) 0)
                     "cursor starts in a wrapped continuation row")))
         (cons (kbd "C-f") (lambda ()
                             (org-table-wrap-inline-interactive--check
                              (= (point) (1+ start)) "C-f moves one actual source character")))
         (cons (kbd "<right>") (lambda ()
                                 (org-table-wrap-inline-interactive--check
                                  (= (point) (+ start 2)) "right arrow stays inside the rendered source")))
         (cons (kbd "C-b") (lambda ()
                             (setq buffer-undo-list nil insert-pos (point))
                             (undo-boundary)))
         (cons "X" (lambda ()
                     (org-table-wrap-inline-interactive--check
                      (and (= (char-before) ?X) (= (point) (1+ insert-pos)))
                      "typing inserts into the actual source cell")
                     (org-table-wrap-inline-interactive--check
                      (equal widths (org-table-wrap-layout-widths
                                     (org-table-wrap-inline--table-layout table)))
                      "typing preserves allocated column widths")
                     (undo-boundary)))
         (cons (kbd "C-/") (lambda ()
                             (org-table-wrap-inline-interactive--check
                              (equal source (buffer-substring-no-properties (point-min) (point-max)))
                              "undo restores the original table source")))
         (cons "Z" #'ignore)
         (cons (kbd "DEL") (lambda ()
                             (let ((current (org-table-wrap-inline--table-layout table)))
                               (org-table-wrap-inline-interactive--check
                                (equal source-rows
                                       (org-table-wrap--parse-table
                                        (org-table-wrap-layout-begin current)
                                        (org-table-wrap-layout-end current)))
                                "backspace deletes the source character without revealing the table"))
                             ;; Native Org preserves alignment padding after deletion.
                             (setq source (buffer-substring-no-properties (point-min) (point-max))
                                   region-start (point))))
         (cons (kbd "C-SPC C-f C-f C-w C-y") (lambda ()
                                               (org-table-wrap-inline-interactive--check
                                                (and (= (point) (+ region-start 2))
                                                     (equal source (buffer-substring-no-properties (point-min) (point-max))))
                                                "kill and yank edit the real source region")))
         (cons (kbd "TAB") (lambda ()
                             (org-table-wrap-inline-interactive--check
                              (= (org-table-current-column) 2) "native Org TAB moves to the next cell")))
         (cons (kbd "<backtab>") (lambda ()
                                   (org-table-wrap-inline-interactive--check
                                    (and (= (org-table-current-column) 1)
                                         (equal widths (org-table-wrap-layout-widths
                                                        (org-table-wrap-inline--table-layout table))))
                                    "native Org backtab returns without reallocating display widths")))
         (cons " several more words which make this cell taller"
               (lambda ()
                 (let ((after (org-table-wrap-inline--table-layout table)))
                   (org-table-wrap-inline-interactive--check
                    (and (equal widths (org-table-wrap-layout-widths after))
                         (> (length (split-string (org-table-wrap-layout-text after) "\n")) lines))
                    "rows grow while column widths remain fixed")
                   (org-table-wrap-inline-interactive--check
                    (and (= (cl-count ?\n source) (cl-count ?\n (buffer-string)))
                         (get-char-property (point) 'org-table-wrap-inline)
                         (not (invisible-p (point))))
                    "the source keeps its original rows and remains editable")))))))

(when (display-graphic-p)
  (menu-bar-mode -1)
  (tool-bar-mode -1)
  (blink-cursor-mode -1)
  (set-frame-size (selected-frame) 90 22))
(run-at-time 0.2 nil #'org-table-wrap-inline-interactive--advance)
