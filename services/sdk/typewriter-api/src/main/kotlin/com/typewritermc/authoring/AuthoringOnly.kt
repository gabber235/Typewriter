package com.typewritermc.authoring

import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterRecordContract

/**
 * A resource for the people who author, such as a note on a page. It does nothing in the game.
 *
 * Publishing leaves it out, with everything only it owns and every item of a list or set that names it. Formulas never
 * see its name. A published resource that needs it outside a list or set cannot be published.
 */
@TypewriterRecordContract
interface AuthoringOnly : Resource
