package com.typewritermc.realm.testing

import com.typewritermc.realm.publication.PublicationFixture
import skirout.editor.v1.publication.PublicationView

/**
 * What this Realm tells the panel about publishing its saved content for the first time: what stands in the way, or what
 * it would release.
 */
suspend fun RealmFixture.panelReview(): PublicationView {
    val publication = PublicationFixture(initial = resources, catalog = views.read { it.catalog.retain() })
    return try {
        publication.publisher.refresh()
        publication.publisher.views.value
    } finally {
        publication.close()
    }
}
