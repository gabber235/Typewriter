package com.typewritermc.types.catalog

import skirout.editor.v1.type_catalog.TypeUse
import java.util.concurrent.atomic.AtomicLong

/** [inner], counting in [resolves] every type it is asked to resolve, so a test can state what a read costs in type work. */
class CountingCatalog(
    private val inner: CheckedCatalog,
    val resolves: AtomicLong = AtomicLong(),
) : CheckedCatalog by inner {
    override fun resolve(candidate: TypeUse): Resolution<CheckedType> = inner.resolve(candidate).also { resolves.incrementAndGet() }

    override fun withContent(source: ContentTypes): CheckedCatalog = CountingCatalog(inner.withContent(source), resolves)
}
