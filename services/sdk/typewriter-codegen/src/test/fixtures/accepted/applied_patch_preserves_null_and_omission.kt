package fixture

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.CatalogGeneration
import com.typewritermc.authoring.Patch
import com.typewritermc.authoring.TypeArguments
import com.typewritermc.authoring.Writes
import com.typewritermc.authoring.patch
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "f0000000000000000000000000000a12")
data class Caption(val title: String?, val color: String)

@TypewriterType(id = "f0000000000000000000000000000a13")
data class Envelope<T>(val content: T)

@TypewriterType(id = "f0000000000000000000000000000a15")
data class StyleSet<T>(val values: Patch<T>)

@TypewriterType(id = "f0000000000000000000000000000a16")
interface Theme { val color: String }

@TypewriterType(id = "f0000000000000000000000000000a17")
data class Panel(val heading: Caption)

fun Writes<Caption>.noTitle() {
    title(null)
}

fun main(args: Array<String>) {
    val labels = EnvelopeDefinition.of(TypeArguments.map(TypeArguments.text, TypeArguments.list(TypeArguments.nullable(TypeArguments.int))))
    val typed: Patch<Envelope<Map<String, List<Int?>>>> = labels.patch { content(mapOf("x" to listOf(null, 3))) }
    check(typed.type == labels.appliedRecord)
    val themes: Patch<Envelope<Theme>> = EnvelopeDefinition.of(ThemeDefinition).patch {}
    check(themes.type.arguments.size == 1)
    val target = EnvelopeDefinition.of(CaptionDefinition)
    val omitted: Patch<Envelope<Caption>> = target.patch {}
    val explicit = target.patch { content(Caption(null, "blue")) }
    check(omitted != explicit)
    val cleared = CaptionDefinition.patch { noTitle() }
    check(cleared != CaptionDefinition.patch {})
    check(cleared == CaptionDefinition.patch { title(null) })
    check(runCatching { CaptionDefinition.patch { noTitle(); title("duplicate") } }.exceptionOrNull() is IllegalArgumentException)

    val catalog = DefaultCheckedCatalog(
        CatalogGeneration(value = "patch"),
        StandardTypes.definitions + listOf(CaptionDefinition.declaration, EnvelopeDefinition.declaration,
            StyleSetDefinition.declaration, PanelDefinition.declaration),
    )
    val bindings = FactoryNativeBindingRegistry(catalog, listOf(CaptionNativeBindingFactory,
        EnvelopeNativeBindingFactory, StyleSetNativeBindingFactory, PanelNativeBindingFactory))
    fun <T> roundTrip(patch: Patch<T>): Patch<T> {
        val style = StyleSetDefinition.id.use(listOf(patch.type.use))
        val checked = (catalog.resolve(style) as Resolution.Ready).value
        @Suppress("UNCHECKED_CAST")
        val binding = bindings.bind(checked) as NativeBinding<StyleSet<T>>
        val stored = binding.encode(StyleSet(patch))
        return binding.decode((checked.complete(stored) as CompletenessResult.Complete).value).values
    }
    check(roundTrip(cleared) == cleared)
    check(roundTrip(omitted) == omitted)
    check(roundTrip(explicit) == explicit)
    check(roundTrip(typed) == typed)
    val nested = PanelDefinition.patch { heading { title(null) } }
    check(roundTrip(nested) == nested)
    val whole = PanelDefinition.patch { heading(Caption(null, "blue")) }
    check(roundTrip(whole) == PanelDefinition.patch { heading { title(null); color("blue") } })
}
