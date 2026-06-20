.PHONY: clean All

All:
	@echo "==========Building project:[ firstprog - Debug ]=========="
	@cd "firstprog" && "$(MAKE)" -f  "firstprog.mk"
clean:
	@echo "==========Cleaning project:[ firstprog - Debug ]----------"
	@cd "firstprog" && "$(MAKE)" -f  "firstprog.mk" clean
