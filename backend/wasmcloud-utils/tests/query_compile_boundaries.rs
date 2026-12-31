//! The query macros build literal reads and committed transactions. Each test here is proven by
//! compiling. What the macros refuse is tested where they decide it, in `wasmcloud-utils-macros`,
//! and the examples on `ReadQuery` and `TransactionQuery` prove that a refusal stops the build.

use serde::Deserialize;
use wasmcloud_utils::{database::TransactionOutcome, read_query, transaction_query};

#[test]
fn a_literal_read_builds_a_query() {
    let _query = read_query!("SELECT * FROM user WHERE id = $user_id;");
}

#[test]
fn a_transaction_builds_a_query_for_an_outcome_tagged_by_kind() {
    #[derive(Deserialize)]
    #[serde(tag = "kind", rename_all = "snake_case")]
    enum Outcome {
        Success {
            #[expect(dead_code, reason = "only its decoding is declared")]
            value: bool,
        },
    }

    let _query = transaction_query!(
        Outcome,
        r#"
        BEGIN TRANSACTION;
        UPDATE user:test SET active = true;
        RETURN { kind: "success", value: true };
        COMMIT TRANSACTION;
        "#,
    );
}

#[test]
fn a_transaction_of_several_statements_decodes_into_its_outcome() {
    #[derive(Deserialize)]
    struct Outcome {
        #[expect(dead_code, reason = "only its decoding is declared")]
        value: bool,
    }

    // Never polled: only a component reaches a database.
    let _unpolled = async {
        let response = transaction_query!(
            Outcome,
            r#"
            BEGIN TRANSACTION;
            LET $first = SELECT * FROM user;
            LET $second = SELECT * FROM organization;
            RETURN { value: array::len($first) >= 0 AND array::len($second) >= 0 };
            COMMIT TRANSACTION;
            "#,
        )
        .execute()
        .await
        .unwrap();
        let _outcome: TransactionOutcome<Outcome> = response.decode().unwrap();
    };
}
