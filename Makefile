.PHONY: status package deploy rollback cd-on cd-off
status package deploy rollback:
	@python3 -B script/cd.py $@

cd-on:
	@git config --local core.hooksPath .githooks
	@git config --local soundcanvas.autodeploy true
	@$(MAKE) status

cd-off:
	@git config --local soundcanvas.autodeploy false
	@$(MAKE) status
