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
                description(literal("The time between two runs, such as 30s, 10m or 1d 12h. At least ${FixedInterval.SHORTEST}."))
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
                        "Five parts with a space between them: minute, hour, day of the month, month and day of the week. " +
                            "A * means every one. $EACH_MONDAY is each Monday at 9:00, $EACH_QUARTER is every 15 minutes, " +
                            "and $EACH_FIRST is midnight on the first of each month.",
                    ),
                )
                textInput { placeholder(EACH_MONDAY) }
            }
            zone {
                label("Time zone")
                description(literal("The place whose clock the schedule follows."))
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
                    emptyText("No time zone has this name")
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
private const val EACH_QUARTER = "*/15 * * * *"
private const val EACH_FIRST = "0 0 1 * *"

private val ZONES =
    ZoneId
        .getAvailableZoneIds()
        .sorted()
        .map { literal(it) }
        .toTypedArray()
