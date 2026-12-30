//! The bucket the pictures are in, and the public address in front of it.

use otel_wasi::{Error, ResultWithSlug};

use crate::{
    organization_pictures as blobstore,
    picture::{SIDE, SMALL_SIDE, Written},
    wasmcloud::blobstore::{container::Container, types::Error as BlobError},
    wit_stream,
};

pub struct Bucket {
    container: Container,
    address: String,
}

impl Bucket {
    /// Opens the bucket named by `PICTURES_BUCKET`, which everybody reads at `PICTURES_ADDRESS`.
    pub async fn open() -> Result<Self, Error> {
        let name = setting("PICTURES_BUCKET")?;
        let address = setting("PICTURES_ADDRESS")?;
        let container = blobstore::get_container(name)
            .await
            .map_err(|error| failed("pictures-bucket-unavailable", &error))?;
        Ok(Self {
            container,
            address: address.trim_end_matches('/').to_owned(),
        })
    }

    /// Where everybody loads the picture `key` from.
    pub fn address_of(&self, key: &str) -> String {
        format!("{}/{}", self.address, file(key, SIDE))
    }

    pub async fn write(&self, key: &str, picture: Written) -> Result<(), Error> {
        // The large one last: it is the address, so once it is there the other is too.
        self.write_file(file(key, SMALL_SIDE), picture.small)
            .await?;
        self.write_file(file(key, SIDE), picture.large).await
    }

    async fn write_file(&self, name: String, content: Vec<u8>) -> Result<(), Error> {
        let (mut sender, receiver) = wit_stream::new();
        wit_bindgen::spawn_local(async move {
            // The host tells through write_data when it did not take everything.
            drop(sender.write_all(content).await);
        });
        self.container
            .write_data(name, receiver)
            .await
            .map_err(|error| failed("picture-write-failed", &error))
    }

    /// Deletes the pictures `keys`. One that is gone already is fine.
    pub async fn delete(&self, keys: &[&str]) -> Result<(), Error> {
        let files = keys
            .iter()
            .flat_map(|key| [file(key, SIDE), file(key, SMALL_SIDE)])
            .collect();
        self.container
            .delete_objects(files)
            .await
            .map_err(|error| failed("picture-delete-failed", &error))
    }
}

/// The name of the picture `key` at `side` pixels.
fn file(key: &str, side: u32) -> String {
    format!("{key}/{side}.webp")
}

fn setting(name: &str) -> Result<String, Error> {
    std::env::var(name).error_with_slug("pictures-setting-missing")
}

fn failed(slug: &'static str, error: &BlobError) -> Error {
    Error::new(slug, format!("{error:?}"))
}
