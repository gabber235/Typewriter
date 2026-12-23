//! The macros accept a fixture with a dependency and a test with named cases, and register each case
//! under its own name.

use component_test::{
    ComponentBuild, FixtureBuilder, FixtureSpec, TestContext, component_fixture, component_test,
    registered_fixtures, registered_tests,
};

#[component_fixture(
    id = "example",
    primary(package = "example-component", target = "example_component"),
    dependency(package = "helper", target = "helper")
)]
struct Example;

impl FixtureSpec for Example {
    fn configure(builder: FixtureBuilder<Self>) -> FixtureBuilder<Self> {
        builder.dependency("helper", |configuration| configuration)
    }
}

#[component_test(Example)]
#[case::zero(0)]
#[case::one(1)]
async fn parameterized(_context: &mut TestContext<Example>, value: u8) {
    assert!(value <= 1);
}

fn main() {
    let fixtures = registered_fixtures().expect("the registered fixtures are valid");
    let [example] = fixtures[..] else {
        panic!("expected one fixture, found {fixtures:?}");
    };
    assert_eq!(example.id, "example");
    assert_eq!(
        example.primary,
        ComponentBuild::primary("example-component", "example_component")
    );
    assert_eq!(
        example.dependencies,
        [ComponentBuild::dependency("helper", "helper")]
    );

    let tests: Vec<_> = registered_tests()
        .expect("the registered tests are valid")
        .into_iter()
        .map(|test| (test.fixture_id, test.function, test.case, test.exact_name))
        .collect();
    assert_eq!(
        tests,
        [
            (
                "example",
                "parameterized",
                Some("one"),
                "named_cases::parameterized__one"
            ),
            (
                "example",
                "parameterized",
                Some("zero"),
                "named_cases::parameterized__zero"
            ),
        ]
    );
}
