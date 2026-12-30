//! Pictures people upload for their organizations.
//!
//! A picture arrives over NATS, is written anew at two sizes and stored in a bucket of the host's
//! blobstore. NATS keeps nothing of it. This is a component of its own, so that only it reaches the
//! bucket, and so that a server without a bucket runs everything else: nobody answers there, and
//! the panel then offers drawn pictures only.
//!
//! The blobstore interface has no words for the type or the caching of a file. Whatever stands in
//! front of the bucket sets those, by the `.webp` the address ends in.

wit_bindgen::generate!({
    with: {
        "wasmcloud:nats/jetstream@0.1.0": wasmcloud_utils::wasmcloud::messaging::jetstream,
        "wasmcloud:nats/core@0.1.0": wasmcloud_utils::wasmcloud::messaging::core,
        "wasmcloud:nats/core-handler@0.1.0": wasmcloud_utils::wasmcloud::messaging::core_handler,
    },
    generate_all,
});

mod bucket;
mod picture;
mod store;

use wasmcloud_utils::{
    transport_routes::organization_pictures::{Handlers, dispatch},
    wasmcloud::messaging::{core_handler::Guest, types},
};

struct Component;
wasmcloud_utils::export!(Component);

impl Guest for Component {
    #[otel_wasi::wasi_instrument(service = "organization-pictures", export)]
    async fn handle_message(msg: types::NatsMessage) -> Result<(), otel_wasi::Error> {
        dispatch(
            msg,
            Handlers {
                organization_pictures_check: store::handle_check,
                organization_picture_store: store::handle_store,
            },
        )
        .await
    }
}
