use std::sync::Arc;

use json_matcher::assert_jm;
use typewriter_component_test::{
    pictures::{ADDRESS, Bucket, Pictures, grainy_png},
    prelude::*,
};
use wasmcloud_utils::skir::base::organization::v1::organization::*;

/// The keys of all pictures the database knows.
const KNOWN: &str = "RETURN array::sort(SELECT VALUE record::id(id) FROM organization_picture)";

#[component_fixture(
    id = "organization-pictures",
    primary(package = "organization-pictures", target = "organization_pictures")
)]
pub struct OrganizationPictures;

impl FixtureSpec for OrganizationPictures {
    fn configure(builder: FixtureBuilder<Self>) -> FixtureBuilder<Self> {
        builder
            .messaging_subscriptions(
                wasmcloud_utils::transport_routes::organization_pictures::SUBSCRIPTIONS,
            )
            .otel()
            .primary(|component| {
                Bucket::settings()
                    .into_iter()
                    .fold(component, |component, (name, value)| {
                        component.environment(name, value)
                    })
            })
            .typewriter_database(SchemaPreset::Organization)
            .extension(Pictures)
    }
}

type Context = TestContext<OrganizationPictures>;

fn bucket(context: &Context) -> anyhow::Result<Arc<Bucket>> {
    context
        .extension::<Bucket>()
        .ok_or_else(|| anyhow::anyhow!("the fixture has a bucket"))
}

async fn store(
    context: &Context,
    png: Vec<u8>,
) -> anyhow::Result<StoreOrganizationPictureResponse> {
    context
        .request(
            from_user(ada(), "organization.pictures.store"),
            &StoreOrganizationPictureRequest {
                png,
                ..Default::default()
            },
        )
        .await
}

/// Stores `png` and gives the key in its address.
async fn stored(context: &Context, png: Vec<u8>) -> anyhow::Result<String> {
    let reply = store(context, png).await?;
    let StoreOrganizationPictureResponse::Success(success) = &reply else {
        anyhow::bail!("unexpected reply: {reply:?}")
    };
    success
        .logo_url
        .strip_prefix(ADDRESS)
        .and_then(|path| path.strip_prefix('/')?.strip_suffix("/512.webp"))
        .map(str::to_owned)
        .ok_or_else(|| anyhow::anyhow!("unexpected address {}", success.logo_url))
}

#[component_test(OrganizationPictures)]
async fn the_heaviest_picture_is_stored_at_both_sizes_under_one_address(
    context: &mut Context,
) -> TestResult {
    Seed::new().user(ada()).apply(context).await?;
    let png = grainy_png(512, 1)?;
    assert!(png.len() > 700_000, "only {} bytes", png.len());

    let key = stored(context, png.clone()).await?;

    let bucket = bucket(context)?;
    let files = [format!("{key}/256.webp"), format!("{key}/512.webp")];
    assert_eq!(bucket.files().await?, files);
    for file in &files {
        assert_eq!(&bucket.read(file).await?[8..12], b"WEBP");
    }
    assert_eq!(stored(context, png).await?, key, "the same picture again");
    assert_jm!(context.database()?.query_json(KNOWN).await?, [key]);
    Ok(())
}

#[component_test(OrganizationPictures)]
async fn a_file_that_is_no_such_picture_leaves_nothing(context: &mut Context) -> TestResult {
    Seed::new().user(ada()).apply(context).await?;

    let reply = store(context, grainy_png(64, 1)?).await?;

    assert!(
        matches!(
            reply,
            StoreOrganizationPictureResponse::PictureInvalidError(_)
        ),
        "{reply:?}"
    );
    assert_eq!(bucket(context)?.files().await?, [""; 0]);
    assert_jm!(context.database()?.query_json(KNOWN).await?, []);
    Ok(())
}

#[component_test(OrganizationPictures)]
async fn a_person_adds_only_so_many_pictures_a_day(context: &mut Context) -> TestResult {
    Seed::new().user(ada()).apply(context).await?;
    let known = stored(context, grainy_png(512, 1)?).await?;
    context
        .database()?
        .execute(
            "FOR $at IN 1..20 { CREATE type::record('organization_picture', <string>$at) SET
                address = 'https://pictures.example.com/' + <string>$at, uploaded_by = (SELECT VALUE id FROM ONLY user LIMIT 1) };",
        )
        .await?;

    let reply = store(context, grainy_png(512, 2)?).await?;

    assert!(
        matches!(
            reply,
            StoreOrganizationPictureResponse::PictureLimitError(_)
        ),
        "{reply:?}"
    );
    assert_eq!(bucket(context)?.files().await?.len(), 2);
    assert_eq!(
        stored(context, grainy_png(512, 1)?).await?,
        known,
        "one that is there already is no new one"
    );
    Ok(())
}

#[component_test(OrganizationPictures)]
async fn pictures_nobody_used_for_a_week_go_away(context: &mut Context) -> TestResult {
    Seed::new()
        .user(ada())
        .organization(&acme(), ada())
        .apply(context)
        .await?;
    let bucket = bucket(context)?;
    for key in ["fresh", "given_up", "unused", "used"] {
        bucket.write(&format!("{key}/256.webp")).await?;
        bucket.write(&format!("{key}/512.webp")).await?;
    }
    context
        .database()?
        .execute(
            "FOR $key IN ['fresh', 'given_up', 'unused', 'used'] {
                CREATE type::record('organization_picture', $key) SET
                    address = 'https://pictures.example.com/' + $key, uploaded_by = (SELECT VALUE id FROM ONLY user LIMIT 1)
            };
            UPDATE organization SET logo_url = 'https://pictures.example.com/used';
            UPDATE organization_picture SET touched_at = time::now() - 8d WHERE record::id(id) != 'fresh';
            UPDATE organization_picture:given_up SET leaving_at = time::now() - 1h;",
        )
        .await?;

    let key = stored(context, grainy_png(512, 1)?).await?;

    let mut left = vec![key, "fresh".to_owned(), "used".to_owned()];
    left.sort();
    assert_eq!(
        context.database()?.query::<String>(KNOWN).await?,
        left,
        "records"
    );
    let files: Vec<String> = left
        .iter()
        .flat_map(|key| [format!("{key}/256.webp"), format!("{key}/512.webp")])
        .collect();
    assert_eq!(bucket.files().await?, files);
    Ok(())
}

#[component_test(OrganizationPictures)]
async fn a_picture_that_was_not_stored_can_be_stored_again(context: &mut Context) -> TestResult {
    Seed::new().user(ada()).apply(context).await?;
    let bucket = bucket(context)?;
    bucket.go_away().await?;

    let reply = store(context, grainy_png(512, 1)?).await?;
    assert!(
        matches!(reply, StoreOrganizationPictureResponse::InternalError(_)),
        "{reply:?}"
    );

    bucket.come_back().await?;
    stored(context, grainy_png(512, 1)?).await?;
    assert_eq!(bucket.files().await?.len(), 2);
    Ok(())
}
