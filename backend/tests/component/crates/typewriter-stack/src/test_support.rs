//! What the crate's tests share: a broker with an author acting as the owner of the stack Realm's
//! organization.

use std::sync::Arc;

use futures_util::StreamExt as _;
use nats_broker::{Account, Broker, Credentials};
use nkeys::KeyPair;

use crate::author::Author;

/// A fresh broker, its account's admin connection, and the author acting as owner `user_ada` of
/// organization `acme`.
pub struct AuthoredBroker {
    _broker: Broker,
    pub account: Account,
    pub admin: async_nats::Client,
    pub author: Author,
}

impl AuthoredBroker {
    pub async fn start() -> Self {
        let broker = Broker::start().await.unwrap();
        let account = broker.account().await.unwrap();
        let admin = account
            .admin()
            .unwrap()
            .connect(account.endpoint())
            .await
            .unwrap();
        Self {
            _broker: broker,
            account,
            admin,
            author: Author {
                owner: "user_ada".into(),
                organization: "acme".into(),
                realm: "r1".into(),
                session: "fedcba9876543210fedcba9876543210".into(),
            },
        }
    }

    /// A user holding the author's permissions.
    pub fn author_credentials(&self) -> Credentials {
        self.account
            .user(&self.author.permissions().unwrap())
            .unwrap()
    }

    /// A connection with the author's permissions, receiving replies below its inbox, as the
    /// game requirements connect with the minted credentials.
    pub async fn author(&self) -> async_nats::Client {
        self.author_at(self.author.inbox().unwrap()).await
    }

    /// The same narrow author using the service reply shape stored routes require.
    pub async fn stored_author(&self) -> async_nats::Client {
        self.author_at(self.author.stored_inbox().unwrap()).await
    }

    async fn author_at(&self, inbox: String) -> async_nats::Client {
        let user = self.author_credentials();
        let key = Arc::new(KeyPair::from_seed(user.seed()).unwrap());
        async_nats::ConnectOptions::with_jwt(user.jwt().to_owned(), move |nonce| {
            let key = key.clone();
            async move { key.sign(&nonce).map_err(async_nats::AuthError::new) }
        })
        .custom_inbox_prefix(inbox)
        .connect(self.account.endpoint())
        .await
        .unwrap()
    }

    /// Answers every request on `subject` with `answer` from the admin connection, once the
    /// broker routes the subject.
    pub async fn answer(&self, subject: &str) {
        let mut requests = self.admin.subscribe(subject.to_owned()).await.unwrap();
        self.account
            .subscription_registered(&self.admin, subject)
            .await
            .unwrap();
        let replier = self.admin.clone();
        tokio::spawn(async move {
            while let Some(request) = requests.next().await {
                if let Some(reply) = request.reply {
                    replier.publish(reply, "answer".into()).await.unwrap();
                }
            }
        });
    }
}
