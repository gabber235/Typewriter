package com.typewritermc.searches

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.types.Color
import com.typewritermc.types.Icon

object SavedSearchConfigurationProvider : Authoring {
    val savedSearchRules =
        SavedSearchDefinition.rules {
            icon { initialize { Icon.Iconify("material-symbols:manage-search") } }
            color { initialize { Color(0xff607d8bu) } }
            filter { initialize { Filter.All() } }
        }
}
