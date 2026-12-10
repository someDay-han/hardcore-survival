extends GutTest

# Harness smoke check: proves GUT actually executes assertions headlessly.
func test_assertions_are_executed() -> void:
	assert_eq(2 * 3, 6, "GUT evaluates assertions and counts a passing test")
