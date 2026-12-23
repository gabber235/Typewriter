use component_test_macros::component_test;

struct Example;
struct TestContext<F>(F);

#[component_test(Example)]
#[case::same(0)]
#[case::same(1)]
async fn duplicate(_context: &mut TestContext<Example>, value: u8) {
    let _ = value;
}

fn main() {}
