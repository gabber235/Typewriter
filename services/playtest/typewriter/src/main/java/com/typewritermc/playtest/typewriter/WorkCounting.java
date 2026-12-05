package com.typewritermc.playtest.typewriter;

import com.typewritermc.loader.api.work.WorkItem;
import com.typewritermc.loader.api.work.WorkKind;
import com.typewritermc.loader.api.work.WorkObserver;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Counts each item of Typewriter's in flight work through [counter] for the players it is for, from its
 * begin to its end, on the thread that begins or ends the item. Work for no subject in particular counts
 * for no player in particular; work only for subjects that are no Minecraft player counts for none. An
 * item that fails fails its counted work with its cause. A parked item, such as a chain waiting for its
 * tick's end, is parked work: it holds no tick, yet its players are not quiet until it ends.
 */
final class WorkCounting implements WorkObserver {
    private final WorkCounter counter;
    private final Map<WorkItem, WorkCounter.Counted> counted = new ConcurrentHashMap<>();

    WorkCounting(WorkCounter counter) {
        this.counter = counter;
    }

    @Override
    public void began(WorkItem item) {
        Set<UUID> players = WorkPlayers.of(item.getSubjects());
        if (players == null || !players.isEmpty()) counted.put(item, counter.begin(players, item.getName(), item.getKind() == WorkKind.Parked));
    }

    @Override
    public void ended(WorkItem item, Throwable failure) {
        WorkCounter.Counted work = counted.remove(item);
        if (work == null) return;
        if (failure == null) work.end();
        else work.failed(failure);
    }
}
