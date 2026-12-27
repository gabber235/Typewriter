package com.typewritermc.engine.paper.text

import com.typewritermc.engine.minecraft.text.NEWER_TAGS
import com.typewritermc.engine.minecraft.text.RichText
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import net.kyori.adventure.text.Component
import net.kyori.adventure.text.minimessage.tag.resolver.TagResolver
import net.kyori.adventure.text.minimessage.tag.standard.StandardTags

/** Which tags a server tells the realm it does not know. */
val PaperTextFormatsTest by testSuite {
    test("a server reports exactly the newer tags its Adventure lacks") {
        unknownTags(TagResolver.standard()) shouldBe emptySet()
        unknownTags(TagResolver.resolver(StandardTags.color(), StandardTags.decorations())) shouldBe NEWER_TAGS
    }

    test("a tag this server does not know shows as the text it is") {
        RichText("<not_a_tag:x>a").toComponent() shouldBe Component.text("<not_a_tag:x>a")
    }
}
