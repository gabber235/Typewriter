package com.typewritermc.testing.gamebridge

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.StoredCodec
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardOpenOption

/** Reports applied ordinary boolean variables for the game harness, never an unsettled prediction. */
@OptIn(GeneratedSdkApi::class)
class StoredBooleanLog(
    private val file: Path,
) {
    private val last = mutableMapOf<StoredPlace, Pair<String, Boolean>>()

    fun applied(
        codec: StoredCodec,
        view: StoredView,
    ) {
        if (!view.ready) return
        for (place in last.keys.toSet() + view.values.keys) {
            if (place in view.pending) continue
            val declaration = place.declaration as? StoredDeclaration.ContentWrapper ?: continue
            if (declaration.value.path != VariableFields.default.path) continue
            val owner = (place.keys.singleOrNull { it.role == "protagonist" }?.owner as? StoredOwner.OneWrapper)?.value ?: continue
            val player = codec.identity(owner) as? Protagonist ?: continue
            if (player.principal.kind != PrincipalId.MINECRAFT) continue
            val token = view.lifetimes[owner] ?: continue
            val stored = view.values[place]
            if (stored != null && stored !is DataValue.BooleanWrapper) continue
            val value = (stored as? DataValue.BooleanWrapper)?.value ?: false
            val answer = token to value
            if (last[place] == answer) continue
            Files.createDirectories(file.parent)
            Files.writeString(
                file,
                "${player.principal.id}\t${declaration.value.resource.value}\t$token\t$value\n",
                StandardOpenOption.CREATE,
                StandardOpenOption.APPEND,
            )
            last[place] = answer
        }
    }
}
