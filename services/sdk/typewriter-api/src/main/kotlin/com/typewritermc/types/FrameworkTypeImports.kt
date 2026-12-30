package com.typewritermc.types

import com.typewritermc.authoring.AuthoringOnly
import com.typewritermc.authoring.Carrier
import com.typewritermc.authoring.CompilationUnit
import com.typewritermc.authoring.GraphLayout
import com.typewritermc.elements.Entry
import com.typewritermc.elements.Keyframe
import com.typewritermc.elements.Segment
import com.typewritermc.events.CalendarSubscriber
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.DeadlineSubscriber
import com.typewritermc.events.Event
import com.typewritermc.events.GoesOnForPlayers
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.VariableOverride
import com.typewritermc.events.VariableSubscriber
import com.typewritermc.time.Recurrence

@TypewriterTypeImports(
    com.typewritermc.identity.Identity::class,
    com.typewritermc.live.Live::class,
    com.typewritermc.live.DecidesLive::class,
    com.typewritermc.live.WatchedEntry::class,
    com.typewritermc.stored.Stored::class,
    com.typewritermc.stored.ServerReport::class,
    com.typewritermc.stored.StoredCall::class,
    com.typewritermc.stored.Write::class,
    com.typewritermc.stored.GuardedWrite::class,
    Color::class,
    AuthoringOnly::class,
    Carrier::class,
    CompilationUnit::class,
    Entry::class,
    StoredVariable::class,
    VariableOverride::class,
    VariableSubscriber::class,
    DeadlineSubscriber::class,
    CalendarSubscriber::class,
    StartsOnServer::class,
    GoesOnForPlayers::class,
    Recurrence::class,
    Event::class,
    CancelableEvent::class,
    SubscribedEvent::class,
    GraphLayout::class,
    Icon::class,
    Icon.Iconify::class,
    Icon.Svg::class,
    ResourceId::class,
    Keyframe::class,
    Segment::class,
)
internal object FrameworkTypeImports
