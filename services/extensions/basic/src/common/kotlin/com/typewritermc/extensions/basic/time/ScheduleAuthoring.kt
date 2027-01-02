package com.typewritermc.extensions.basic.time

import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.listExpr
import com.typewritermc.expression.literal
import com.typewritermc.presentation.limit
import com.typewritermc.time.TimeZoneDefinition
import java.time.ZoneId

/** How a creator fills in when something comes back. */
object ScheduleAuthoring : Authoring {
    val intervalView =
        FixedIntervalDefinition.presentation {
            every {
                label("Every")
                description(literal("Use at least `${FixedInterval.SHORTEST}`. For example, `1d 12h` means one day and 12 hours."))
                durationInput {
                    placeholder("10m")
                    minimum(FixedInterval.SHORTEST)
                    maximum(FixedInterval.LONGEST)
                }
            }
            remainingFields()
        }

    val cronView =
        CronDefinition.presentation {
            expression {
                label("When")
                description(
                    literal(
                        "Enter the minute, hour, day of month, month and day of week, separated by spaces. Use `*` for any value. " +
                            "`$EACH_MONDAY` means every Monday at 9 am.",
                    ),
                )
                textInput { placeholder(EACH_MONDAY) }
            }
            zone {
                label("Time zone")
                description(literal("Runs by the local clock in this zone, even when the clocks change."))
            }
            remainingFields()
        }

    /**
     * Offers every zone a schedule accepts, as the Java that checks it knows them, and nothing else. The list is here and
     * not beside the type in the SDK, so a catalog without Basic does not carry it.
     */
    val zoneView =
        TimeZoneDefinition.presentation {
            id {
                semanticLabel(literal("Time zone"))
                searchInput<String, String> {
                    placeholder("Search by city or region")
                    emptyText("No matching time zone. Try another city or region.")
                    result {
                        selectedValue(row)
                        label(row)
                        presentation { text(row) }
                    }
                    provider(
                        sources
                            .staticValues(listExpr(*ZONES)) { it }
                            .rank { field(row) }
                            .limit(literal(50)),
                    )
                }
            }
            remainingFields()
        }
}

private const val EACH_MONDAY = "0 9 * * MON"

private val ZONES =
    ZoneId
        .getAvailableZoneIds()
        .sorted()
        .map { literal(it) }
        .toTypedArray()
