//! The bucket of the pictures component, in memory behind the host's real blobstore plugin, and
//! the PNG files people upload to it.

use std::sync::Arc;

use anyhow::{Result, anyhow};
use component_test::{FixtureExtension, ProvisionContext};
use wash_runtime::{
    plugin::{
        HostPlugin, PluginEgressPolicy,
        multiplex::BackendProvider,
        wasi_blobstore::{
            BlobBackend, BlobBackendError, BlobId, InMemoryBackend, MultiplexedAsyncBlobstore,
        },
    },
    wit::{Config, WitInterface},
};

const BUCKET: &str = "pictures";
/// The public address in front of the bucket.
pub const ADDRESS: &str = "https://pictures.example.com";
/// The name the host's binding of the bucket has.
const BINDING: &str = "organization-pictures";

/// The bucket, which exists before the component starts, as the real one does.
#[derive(Clone)]
pub struct Bucket(Arc<InMemoryBackend>);

impl Bucket {
    pub async fn in_memory() -> Result<Self> {
        let bucket = Self(Arc::new(InMemoryBackend::new()));
        bucket.come_back().await?;
        Ok(bucket)
    }

    /// The host plugin that leads to this bucket.
    pub fn plugin(&self) -> Arc<dyn HostPlugin> {
        Arc::new(MultiplexedAsyncBlobstore::new().with_provider(Arc::new(self.clone())))
    }

    /// What the workload asks the host for.
    pub fn interface() -> WitInterface {
        let mut interface = WitInterface::from("wasmcloud:blobstore/blobstore,container@0.1.0");
        interface.name = Some(BINDING.to_owned());
        interface.config = Config::from([("backend", "in-memory")]);
        interface
    }

    /// The settings of the component.
    pub fn settings() -> [(String, String); 2] {
        [("PICTURES_BUCKET", BUCKET), ("PICTURES_ADDRESS", ADDRESS)]
            .map(|(name, value)| (name.to_owned(), value.to_owned()))
    }

    pub async fn files(&self) -> Result<Vec<String>> {
        self.0.list_objects(BUCKET).await.map_err(failed)
    }

    pub async fn read(&self, name: &str) -> Result<Vec<u8>> {
        self.0
            .get_data(BUCKET, name, 0, u64::MAX)
            .await
            .map_err(failed)
    }

    pub async fn write(&self, name: &str) -> Result<()> {
        self.0
            .write_data(BUCKET, name, b"a picture".to_vec())
            .await
            .map_err(failed)
    }

    /// Takes the bucket away with all that is in it, until it is there again.
    pub async fn go_away(&self) -> Result<()> {
        self.0.delete_container(BUCKET).await.map_err(failed)
    }

    pub async fn come_back(&self) -> Result<()> {
        self.0.create_container(BUCKET).await.map_err(failed)
    }
}

fn failed(error: BlobBackendError) -> anyhow::Error {
    anyhow!("the bucket in memory: {error}")
}

#[async_trait::async_trait]
impl BackendProvider<BlobId> for Bucket {
    fn backend_type(&self) -> &'static str {
        "in-memory"
    }

    async fn instantiate(&self, _: &Config, _: Option<&PluginEgressPolicy>) -> Result<BlobId> {
        Ok(self.0.clone())
    }

    fn check_egress(&self, _: &Config, _: &PluginEgressPolicy) -> Result<()> {
        Ok(())
    }
}

/// Gives a fixture's component a [`Bucket`], which is its handle.
pub struct Pictures;

#[async_trait::async_trait]
impl FixtureExtension for Pictures {
    type Handle = Bucket;

    async fn provision(&mut self, context: &mut ProvisionContext) -> Result<Bucket> {
        let bucket = Bucket::in_memory().await?;
        context.plugin(bucket.plugin());
        context.interface(Bucket::interface());
        Ok(bucket)
    }
}

/// A PNG of `side` pixels full of grain, which weighs about as much as such a file can. Another
/// `seed` gives another picture.
pub fn grainy_png(side: u32, seed: u32) -> Result<Vec<u8>> {
    let mut state = seed.wrapping_mul(2_654_435_761) | 1;
    let pixels: Vec<u8> = (0..side * side)
        .flat_map(|_| {
            // Xorshift, so every run draws the same grain.
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            let [red, green, blue, _] = state.to_le_bytes();
            [red, green, blue, u8::MAX]
        })
        .collect();
    let mut file = Vec::new();
    let mut encoder = png::Encoder::new(&mut file, side, side);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header()?;
    writer.write_image_data(&pixels)?;
    writer.finish()?;
    Ok(file)
}
