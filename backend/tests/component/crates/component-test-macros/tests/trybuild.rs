//! The macros refuse a wrong test at compile time and point at the offending code.
//!
//! trybuild compiles the dependencies of the crate it runs in once more, in a target of its own, so
//! these cases live here and not in `component-test`, which brings the whole wasm host.

#[test]
fn rejected_component_tests() {
    trybuild::TestCases::new().compile_fail("tests/ui/fail/*.rs");
}
