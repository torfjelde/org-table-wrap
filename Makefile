EMACS ?= emacs

.PHONY: test test-inline-interactive compile clean

test:
	$(EMACS) -Q --batch \
	  -L . -L test \
	  -l org-table-wrap.el \
	  -l org-table-wrap-test.el \
	  -l org-table-wrap-inline-test.el \
	  -f ert-run-tests-batch-and-exit

test-inline-interactive:
	python3 test/run-inline-interactive.py --emacs "$(EMACS)"

compile:
	$(EMACS) -Q --batch \
	  -L . \
	  --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile org-table-wrap.el org-table-wrap-layout.el org-table-wrap-inline.el

clean:
	rm -f *.elc
