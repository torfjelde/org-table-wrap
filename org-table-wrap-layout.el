;;; org-table-wrap-layout.el --- Source-aware wrapped table layouts -*- lexical-binding: t; -*-

;; Copyright (C) 2026
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Layout data for experimental inline editing.  Rendering changes strings and
;; overlays only; source text and its undo history remain untouched.

;;; Code:
(require 'cl-lib)
(require 'org-table-wrap)

(cl-defstruct (org-table-wrap-layout
               (:constructor org-table-wrap-layout--create))
  "A wrapped view and position maps for a source table."
  begin end widths text source-map display-map rows)

(defun org-table-wrap-layout--source-rows (beg end)
  "Parse BEG..END into source bounds and position-tagged row contents."
  (let (rows)
    (save-excursion
      (goto-char beg)
      (while (< (point) end)
        (let* ((start (point))
               (line (buffer-substring start (line-end-position))))
          (dotimes (i (length line))
            (put-text-property i (1+ i) 'org-table-wrap-source-position
                               (+ start i) line))
          (let ((row (org-table-wrap--parse-row line)))
            (when row (push (list start (line-end-position) row) rows))))
        (forward-line 1)))
    (nreverse rows)))

(defun org-table-wrap-layout--widths (rows available previous)
  "Allocate ROWS within AVAILABLE columns, retaining valid PREVIOUS widths."
  (let ((ncols (org-table-wrap--num-columns rows)))
    (when (> ncols 0)
      (if (and (vectorp previous) (= (length previous) ncols))
          (copy-sequence previous)
        (let* ((natural (org-table-wrap--natural-widths rows ncols))
               (overhead (+ (1+ ncols) (* 2 org-table-wrap-padding ncols)))
               (usable (max ncols (- available overhead))))
          (dotimes (i ncols)
            (aset natural i (max 1 (aref natural i))))
          (if (<= (apply #'+ (append natural nil)) usable)
              natural
            (org-table-wrap--allocate-widths natural usable)))))))

(defun org-table-wrap-layout--fill-map (map fallback)
  "Fill gaps in MAP with the closest mapped position, or FALLBACK.
Padding and whitespace omitted by word wrapping use the nearest source
character.  Prefer the following character when both are equally close."
  (let ((following (make-vector (length map) nil))
        next previous)
    (cl-loop for i downfrom (1- (length map)) to 0 do
             (when (aref map i) (setq next i))
             (aset following i next))
    (dotimes (i (length map))
      (if (aref map i)
          (setq previous i)
        (let* ((next-index (aref following i))
               (nearest (cond
                         ((null previous) next-index)
                         ((null next-index) previous)
                         ((<= (- next-index i) (- i previous)) next-index)
                         (t previous))))
          (aset map i (if nearest (aref map nearest) fallback)))))
    map))

(defun org-table-wrap-layout-build (beg end available &optional previous-widths)
  "Build a source-aware layout for BEG..END using AVAILABLE columns.
Keep PREVIOUS-WIDTHS for an existing table with the same number of columns.
Return nil for tables without any cells."
  (let* ((source-rows (org-table-wrap-layout--source-rows beg end))
         (rows (mapcar #'caddr source-rows))
         (widths (org-table-wrap-layout--widths rows available previous-widths)))
    (when widths
      (let* ((indent (save-excursion
                       (goto-char beg)
                       (buffer-substring-no-properties
                        (point) (progn (skip-chars-forward " \t") (point)))))
             (row-count (length source-rows))
             (offset 0)
             row-layouts chunks)
        (cl-loop for source-row in source-rows
                 for number from 0 do
                 (pcase-let* ((`(,start ,finish ,row) source-row)
                              (first (= number 0))
                              (last (= number (1- row-count)))
                              (lines
                               (if (eq row 'hline)
                                   (list (org-table-wrap--build-hline
                                          widths (cond (first 'top)
                                                       (last 'bottom)
                                                       (t 'middle))))
                                 (org-table-wrap--render-data-row row widths))))
                   (when (and org-table-wrap-use-unicode first (not (eq row 'hline)))
                     (push (org-table-wrap--build-hline widths 'top) lines))
                   (when (and org-table-wrap-use-unicode last (not (eq row 'hline)))
                     (setq lines (append lines (list (org-table-wrap--build-hline widths 'bottom)))))
                   (let* ((row-text (mapconcat (lambda (line) (concat indent line)) lines "\n"))
                          (chunk (concat row-text (if (eq (char-after finish) ?\n) "\n" ""))))
                     (org-table-wrap--add-face row-text 'org-table)
                     (org-table-wrap--add-face chunk 'org-table)
                     (push (list :begin start :end finish :offset offset :text row-text) row-layouts)
                     (push chunk chunks)
                     (setq offset (+ offset (length chunk))))))
        (let* ((text (apply #'concat (nreverse chunks)))
               (source-map (make-vector (1+ (- end beg)) nil))
               (display-map (make-vector (length text) nil)))
          (dotimes (i (length text))
            (when-let* ((pos (get-text-property
                              i 'org-table-wrap-source-position text)))
              (when (and (<= beg pos) (< pos end))
                (aset source-map (- pos beg) i)
                (aset display-map i pos))))
          (org-table-wrap-layout--fill-map source-map 0)
          (org-table-wrap-layout--fill-map display-map beg)
          (org-table-wrap-layout--create
           :begin beg :end end :widths widths :text text
           :source-map source-map :display-map display-map
           :rows (nreverse row-layouts)))))))

(defun org-table-wrap-layout-display-position (layout source-position)
  "Map SOURCE-POSITION to its character index in LAYOUT's rendered string."
  (let ((map (org-table-wrap-layout-source-map layout)))
    (aref map (max 0 (min (1- (length map))
                          (- source-position
                             (org-table-wrap-layout-begin layout)))))))

(defun org-table-wrap-layout-source-position (layout display-position)
  "Map DISPLAY-POSITION in LAYOUT to its nearest real source position."
  (let ((map (org-table-wrap-layout-display-map layout)))
    (aref map (max 0 (min (1- (length map)) display-position)))))

(provide 'org-table-wrap-layout)
;;; org-table-wrap-layout.el ends here
