use component_test_macros::component_test;

struct Example;
struct TestContext<F>(F);

#[component_test(Example)]
fn synchronous(_context: &mut TestContext<Example>) {}

fn main() {}
