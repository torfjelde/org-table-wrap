;;; org-table-wrap-inline-test.el --- Inline editing foundation tests -*- lexical-binding: t; -*-

(require 'ert)
(setq load-prefer-newer t)
(require 'org-table-wrap-inline)

(defconst org-table-wrap-inline-test--source
  "Before\n| alpha beta gamma delta | one two three four |\n|---+---|\n| epsilon | five |\nAfter\n")

(defmacro org-table-wrap-inline-test--with-buffer (&rest body)
  "Evaluate BODY in a native-style Org table with a 30-column display."
  (declare (indent 0) (debug t))
  `(with-temp-buffer
     (org-mode)
     (insert org-table-wrap-inline-test--source)
     (goto-char (point-min))
     (let ((org-table-wrap-use-unicode nil))
       (cl-letf (((symbol-function 'org-table-wrap--available-width)
                  (lambda (&optional _) 30)))
         (unwind-protect (progn ,@body)
           (when org-table-wrap-inline-mode (org-table-wrap-inline-mode -1))
           (when org-table-wrap-mode (org-table-wrap-mode -1)))))))

(defun org-table-wrap-inline-test--bounds ()
  "Return the first test table's bounds."
  (car (org-table-wrap--find-tables)))

(ert-deftest org-table-wrap-inline-test-source-maps-roundtrip ()
  "Every rendered source glyph points back to the same actual character."
  (org-table-wrap-inline-test--with-buffer
   (pcase-let* ((`(,beg ,end) (org-table-wrap-inline-test--bounds))
                (source (buffer-string))
                (layout (org-table-wrap-layout-build beg end 30))
                (text (org-table-wrap-layout-text layout)))
     (dotimes (i (length text))
       (when-let* ((pos (get-text-property i 'org-table-wrap-source-position text)))
         (should (= (aref text i) (char-after pos)))
         (should (= (org-table-wrap-layout-display-position layout pos) i))
         (should (= (org-table-wrap-layout-source-position layout i) pos))))
     (should (equal source (buffer-string)))
     (should (= (length (org-table-wrap-layout-source-map layout))
                (1+ (- end beg)))))))

(ert-deftest org-table-wrap-inline-test-widths-frozen-and-rows-grow ()
  "Typing grows rows without reallocating their column widths."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-inline-mode 1)
   (let* ((table (car org-table-wrap-inline--tables))
          (before (org-table-wrap-inline--table-layout table))
          (widths (copy-sequence (org-table-wrap-layout-widths before)))
          (lines (length (split-string (org-table-wrap-layout-text before) "\n"))))
     (search-forward "alpha")
     (insert " several additional words which make this cell much taller")
     (org-table-wrap-inline--post-command)
     (let ((after (org-table-wrap-inline--table-layout
                   (car org-table-wrap-inline--tables))))
       (should (equal widths (org-table-wrap-layout-widths after)))
       (should (> (length (split-string (org-table-wrap-layout-text after) "\n"))
                  lines))
       (should (get-char-property (point) 'org-table-wrap-inline))
       (should-not (invisible-p (point)))))))

(ert-deftest org-table-wrap-inline-test-reflow-reallocates-widths ()
  "Only explicit reflow reallocates an existing table's columns."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-inline-mode 1)
   (let ((widths (copy-sequence
                  (org-table-wrap-layout-widths
                   (org-table-wrap-inline--table-layout
                    (car org-table-wrap-inline--tables))))))
     (search-forward "alpha")
     (insert (make-string 100 ?x))
     (org-table-wrap-inline--post-command)
     (should (equal widths (org-table-wrap-layout-widths
                            (org-table-wrap-inline--table-layout
                             (car org-table-wrap-inline--tables)))))
     (org-table-wrap-inline-reflow)
     (should-not (equal widths (org-table-wrap-layout-widths
                                (org-table-wrap-inline--table-layout
                                 (car org-table-wrap-inline--tables))))))))

(ert-deftest org-table-wrap-inline-test-map-whitespace-and-wide-characters ()
  "Collapsed spaces and wide characters retain valid source/display maps."
  (org-table-wrap-inline-test--with-buffer
   (erase-buffer)
   (insert "  | 界界  alpha beta | 🙂🙂 gamma |\n  | | |\n")
   (let* ((layout (org-table-wrap-layout-build (point-min) (point-max) 25))
          (text (org-table-wrap-layout-text layout)))
     (dotimes (i (length (org-table-wrap-layout-source-map layout)))
       (should (< (org-table-wrap-layout-display-position layout (1+ i))
                  (length text))))
     (dotimes (i (length text))
       (let ((pos (org-table-wrap-layout-source-position layout i)))
         (should (<= (point-min) pos))
         (should (< pos (point-max)))))
     (dolist (line (split-string text "\n" t))
       (should (string-prefix-p "  |" line))))))

(ert-deftest org-table-wrap-inline-test-rendering-does-not-change-undo ()
  "Rendering and cursor updates do not modify source or its undo history."
  (org-table-wrap-inline-test--with-buffer
   (buffer-enable-undo)
   (setq buffer-undo-list nil)
   (set-buffer-modified-p nil)
   (let ((source (buffer-string)))
     (org-table-wrap-inline-mode 1)
     (search-forward "alpha")
     (org-table-wrap-inline--post-command)
     (should (equal source (buffer-string)))
     (should-not (buffer-modified-p))
     (should-not buffer-undo-list))))

(ert-deftest org-table-wrap-inline-test-undo-source-edit ()
  "Undo restores the actual cell content while its replacement stays active."
  (org-table-wrap-inline-test--with-buffer
   (buffer-enable-undo)
   (org-table-wrap-inline-mode 1)
   (setq buffer-undo-list nil)
   (let ((source (buffer-string)))
     (search-forward "alpha")
     (undo-boundary)
     (insert " edited")
     (undo-boundary)
     (org-table-wrap-inline--post-command)
     (undo-only 1)
     (org-table-wrap-inline--post-command)
     (should (equal source (buffer-string)))
     (should (= (length org-table-wrap-inline--tables) 1)))))

(ert-deftest org-table-wrap-inline-test-point-adjustment-is-local-to-table ()
  "Only commands ending inside a rendered table suppress point adjustment."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-inline-mode 1)
   (let ((disable-point-adjustment nil))
     (search-forward "alpha")
     (org-table-wrap-inline--post-command)
     (should disable-point-adjustment)
     (setq disable-point-adjustment nil)
     (goto-char (point-min))
     (org-table-wrap-inline--post-command)
     (should-not disable-point-adjustment))))

(ert-deftest org-table-wrap-inline-test-restores-prior-mode-and-cleans-up ()
  "Repeated enabling and disabling restores the previous wrapping mode."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-mode 1)
   (org-table-wrap-inline-mode 1)
   (org-table-wrap-inline-mode 1)
   (should-not org-table-wrap-mode)
   (search-forward "gamma")
   (org-table-wrap-inline--post-command)
   (let* ((table (car org-table-wrap-inline--tables))
          (overlay (org-table-wrap-inline--table-overlay table))
          (pieces (org-table-wrap-inline--table-pieces table))
          (marker (org-table-wrap-inline--table-begin table)))
     (org-table-wrap-inline-mode -1)
     (should org-table-wrap-mode)
     (should-not (overlay-buffer overlay))
     (should (cl-every (lambda (ov) (not (overlay-buffer ov))) pieces))
     (should-not (marker-position marker))
     (should-not org-table-wrap-inline--tables)
     (should-not (memq #'org-table-wrap-inline--changed after-change-functions))
     (should-not (memq #'org-table-wrap-inline--post-command post-command-hook)))))

(ert-deftest org-table-wrap-inline-test-edits-before-table-keep-widths ()
  "Tracking markers follow edits before a table without losing fixed widths."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-inline-mode 1)
   (let ((widths (copy-sequence
                  (org-table-wrap-layout-widths
                   (org-table-wrap-inline--table-layout
                    (car org-table-wrap-inline--tables))))))
     (goto-char (point-min))
     (insert "A new introductory line.\n")
     (org-table-wrap-inline--post-command)
     (should (= (length org-table-wrap-inline--tables) 1))
     (should (equal widths (org-table-wrap-layout-widths
                            (org-table-wrap-inline--table-layout
                             (car org-table-wrap-inline--tables))))))))

(ert-deftest org-table-wrap-inline-test-column-operation-rebuilds-shape ()
  "An Org column insertion rebuilds a layout with the new column count."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-inline-mode 1)
   (search-forward "alpha")
   (org-table-insert-column)
   (org-table-wrap-inline--post-command)
   (should (= (length (org-table-wrap-layout-widths
                       (org-table-wrap-inline--table-layout
                        (car org-table-wrap-inline--tables))))
              3))))

(ert-deftest org-table-wrap-inline-test-major-mode-change-releases-view ()
  "Changing major mode releases resources without restoring Org display hooks."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-mode 1)
   (org-table-wrap-inline-mode 1)
   (let ((overlay (org-table-wrap-inline--table-overlay
                   (car org-table-wrap-inline--tables))))
     (fundamental-mode)
     (should-not (overlay-buffer overlay))
     (should-not org-table-wrap-inline-mode)
     (should-not org-table-wrap-mode))))

(ert-deftest org-table-wrap-inline-test-rejects-non-org-buffers ()
  "The opt-in prototype rejects activation outside Org mode."
  (with-temp-buffer
    (should-error (org-table-wrap-inline-mode 1) :type 'user-error)
    (should-not org-table-wrap-inline-mode)))

(ert-deftest org-table-wrap-inline-test-restores-line-truncation ()
  "Enable cursor painting on continuation lines and restore the old setting."
  (org-table-wrap-inline-test--with-buffer
   (setq-local truncate-lines t)
   (org-table-wrap-inline-mode 1)
   (should-not truncate-lines)
   (org-table-wrap-inline-mode -1)
   (should (local-variable-p 'truncate-lines))
   (should truncate-lines)
   (kill-local-variable 'truncate-lines)
   (let ((default (default-value 'truncate-lines)))
     (org-table-wrap-inline-mode 1)
     (should-not truncate-lines)
     (org-table-wrap-inline-mode -1)
     (should-not (local-variable-p 'truncate-lines))
     (should (eq truncate-lines default)))))

(ert-deftest org-table-wrap-inline-test-each-source-row-has-a-replacement ()
  "Each source row keeps its newline visible and can host the real cursor."
  (org-table-wrap-inline-test--with-buffer
   (org-table-wrap-inline-mode 1)
   (let ((table (car org-table-wrap-inline--tables)))
     (should (= (length (org-table-wrap-inline--table-overlays table)) 3))
     (dolist (entry (org-table-wrap-inline--table-overlays table))
       (let ((ov (car entry)))
         (should (eq (char-after (overlay-end ov)) ?\n))
         (when-let* ((display (overlay-get ov 'display)))
           (should-not (string-suffix-p "\n" display)))))
     (search-forward "epsilon")
     (backward-char 3)
     (org-table-wrap-inline--post-command)
     (should (org-table-wrap-inline--table-pieces table))
     (should-not (get-char-property (point) 'display))
     (should-not (invisible-p (point))))))

(ert-deftest org-table-wrap-inline-test-preserves-renderer-appearance ()
  "Per-row replacements retain both established Unicode and native styles."
  (org-table-wrap-inline-test--with-buffer
   (dolist (unicode '(nil t))
     (let ((org-table-wrap-use-unicode unicode))
       (pcase-let* ((`(,beg ,end) (org-table-wrap-inline-test--bounds))
                    (layout (org-table-wrap-layout-build beg end 30))
                    (expected (concat
                               (org-table-wrap--build-display-string
                                (org-table-wrap--parse-table beg end)
                                (org-table-wrap-layout-widths layout))
                               "\n")))
         (should (equal (substring-no-properties (org-table-wrap-layout-text layout))
                        (substring-no-properties expected))))))))

(ert-deftest org-table-wrap-inline-test-table-at-eof ()
  "Editing a table at EOF does not introduce a source or display newline."
  (org-table-wrap-inline-test--with-buffer
   (erase-buffer)
   (insert "| alpha beta gamma | one two |")
   (goto-char (point-min))
   (org-table-wrap-inline-mode 1)
   (let* ((table (car org-table-wrap-inline--tables))
          (ov (org-table-wrap-inline--table-overlay table)))
     (should (= (overlay-end ov) (point-max)))
     (should-not (string-suffix-p "\n" (overlay-get ov 'display)))
     (should-not (eq (char-before (point-max)) ?\n))
     (search-forward "alpha")
     (insert " additional")
     (org-table-wrap-inline--post-command)
     (should-not (eq (char-before (point-max)) ?\n)))))

(provide 'org-table-wrap-inline-test)
;;; org-table-wrap-inline-test.el ends here
