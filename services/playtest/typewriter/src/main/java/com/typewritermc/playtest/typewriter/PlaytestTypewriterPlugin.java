package com.typewritermc.playtest.typewriter;

import com.typewritermc.loader.api.HostRollouts;
import com.typewritermc.loader.api.work.InFlightWork;
import com.typewritermc.playtest.plugin.PlayerWork;
import com.typewritermc.playtest.plugin.ReadyHold;
import java.util.Set;
import java.util.UUID;
import org.bukkit.plugin.java.JavaPlugin;

/**
 * Counts every item of the work in flight in Typewriter's engines on this Paper as {@link PlayerWork} of
 * the players it is for, so a tick waits until the work a tick caused ended, and failed work fails the
 * attempts of its players. Work for no subject in particular counts for every claimed player; work only
 * for subjects that are no Minecraft player counts for none. A chain parked until its tick ends holds no
 * tick, yet its players are not quiet until it ran.
 *
 * <p>The Paper is not ready, and serves no attempt, until Typewriter's host activated its first projection:
 * before that, no engine runs what the attempt's checks look at.
 */
public final class PlaytestTypewriterPlugin extends JavaPlugin {
    private AutoCloseable observing;
    private AutoCloseable rollouts;

    @Override
    public void onEnable() {
        InFlightWork work = getServer().getServicesManager().load(InFlightWork.class);
        if (work == null) throw new IllegalStateException("The Typewriter plugin registered no InFlightWork service.");
        HostRollouts activated = getServer().getServicesManager().load(HostRollouts.class);
        if (activated == null) throw new IllegalStateException("The Typewriter plugin registered no HostRollouts service.");
        observing = work.observe(new WorkCounting(PlaytestTypewriterPlugin::playerWork));
        ReadyHold firstRollout = ReadyHold.take("Typewriter's first rollout to reach active");
        rollouts = activated.observe(projection -> firstRollout.release());
    }

    @Override
    public void onDisable() {
        try {
            if (rollouts != null) rollouts.close();
            if (observing != null) observing.close();
        } catch (Exception failure) {
            throw new IllegalStateException("Typewriter's in flight work or rollouts could not stop being observed.", failure);
        }
    }

    /** Counts each piece of work as the framework's {@link PlayerWork} of its players, parked work as parked and a stimulus as a stimulus. */
    private static WorkCounter.Counted playerWork(Set<UUID> players, String name, WorkCounter.Kind kind) {
        PlayerWork work = switch (kind) {
            case PARKED -> PlayerWork.parked(players, name);
            case STIMULUS -> PlayerWork.stimulus(players, name);
            case RUNNING -> players == null ? PlayerWork.server(name) : PlayerWork.begin(players, name);
        };
        return new WorkCounter.Counted() {
            @Override
            public void end() {
                work.end();
            }

            @Override
            public void failed(Throwable cause) {
                work.failed(cause);
            }
        };
    }
}
