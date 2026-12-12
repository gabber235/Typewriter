package com.typewritermc.playtest.typewriter;

import com.typewritermc.loader.api.HostRollouts;
import com.typewritermc.playtest.plugin.ReadyHold;
import org.bukkit.plugin.java.JavaPlugin;

/**
 * Holds this Paper's readiness until Typewriter's host activated its first projection: the Paper serves
 * no attempt before that, since no engine runs what the attempt's checks look at.
 */
public final class PlaytestTypewriterPlugin extends JavaPlugin {
    private AutoCloseable rollouts;

    @Override
    public void onEnable() {
        HostRollouts activated = getServer().getServicesManager().load(HostRollouts.class);
        if (activated == null) throw new IllegalStateException("The Typewriter plugin registered no HostRollouts service.");
        ReadyHold firstRollout = ReadyHold.take("Typewriter's first rollout to reach active");
        rollouts = activated.observe(projection -> firstRollout.release());
    }

    @Override
    public void onDisable() {
        try {
            if (rollouts != null) rollouts.close();
        } catch (Exception failure) {
            throw new IllegalStateException("Typewriter's rollouts could not stop being observed.", failure);
        }
    }
}
