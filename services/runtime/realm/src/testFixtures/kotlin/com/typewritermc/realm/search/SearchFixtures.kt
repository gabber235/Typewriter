package com.typewritermc.realm.search

import com.typewritermc.types.qualified
import skirout.editor.v1.type_catalog.TypeDefinitionId

internal fun definition(name: String): TypeDefinitionId = TypeDefinitionId.qualified("test", name)
