package com.typewritermc.playtest.plugin;

import com.destroystokyo.paper.profile.PlayerProfile;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import java.util.concurrent.ThreadLocalRandom;
import net.kyori.adventure.bossbar.BossBar;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer;
import net.kyori.adventure.util.TriState;
import net.minecraft.core.registries.BuiltInRegistries;
import net.minecraft.resources.Identifier;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.stats.ServerStatsCounter;
import net.minecraft.stats.Stat;
import net.minecraft.stats.StatType;
import net.minecraft.world.item.ItemCooldowns;
import org.bukkit.Bukkit;
import org.bukkit.GameMode;
import org.bukkit.NamespacedKey;
import org.bukkit.Registry;
import org.bukkit.advancement.Advancement;
import org.bukkit.advancement.AdvancementProgress;
import org.bukkit.attribute.Attribute;
import org.bukkit.attribute.AttributeInstance;
import org.bukkit.attribute.AttributeModifier;
import org.bukkit.craftbukkit.attribute.CraftAttribute;
import org.bukkit.craftbukkit.entity.CraftPlayer;
import org.bukkit.entity.Player;
import org.bukkit.entity.Pose;
import org.bukkit.scoreboard.Scoreboard;
import org.bukkit.scoreboard.Team;

/**
 * Each kind of vanilla and Paper state a player keeps: how Paper wipes it to what a player who never
 * played has. Paper wipes the kinds in this order, as some depend on others: the game mode decides
 * whether the player may fly, effects and attributes decide its maximum health. Main thread only.
 */
@SuppressWarnings("deprecation") // Paper deprecates the shoulder entity calls, the only way to reach that state.
enum PaperState {
    /** Closing the container also closes every other screen on the client, a sign editor among them. */
    OPEN_CONTAINER {
        @Override
        void wipe(Player player) {
            player.closeInventory();
        }
    },
    RIDING {
        @Override
        void wipe(Player player) {
            player.leaveVehicle();
            player.eject();
            player.setShoulderEntityLeft(null);
            player.setShoulderEntityRight(null);
        }
    },
    GAME_MODE {
        @Override
        void wipe(Player player) {
            player.setGameMode(Bukkit.getDefaultGameMode());
        }
    },
    /** After the game mode, which decides whether a new player may fly. */
    FLIGHT {
        @Override
        void wipe(Player player) {
            player.setAllowFlight(mayFly(player));
            player.setFlying(player.getGameMode() == GameMode.SPECTATOR);
            player.setFlyingFallDamage(TriState.NOT_SET);
        }

        private static boolean mayFly(Player player) {
            return player.getGameMode() == GameMode.CREATIVE || player.getGameMode() == GameMode.SPECTATOR;
        }
    },
    SPEED {
        @Override
        void wipe(Player player) {
            player.setWalkSpeed(WALK_SPEED);
            player.setFlySpeed(FLY_SPEED);
        }
    },
    /** Before the attributes, as an effect brings attribute modifiers of its own. */
    EFFECTS {
        @Override
        void wipe(Player player) {
            player.clearActivePotionEffects();
        }
    },
    /**
     * Vanilla gives a creative player its reach modifiers again every tick, and a sprinting player its
     * speed modifier, all in the minecraft namespace; the wipe resets every base value and modifier.
     */
    ATTRIBUTES {
        @Override
        void wipe(Player player) {
            var attributes = handle(player).getAttributes();
            for (Attribute attribute : Registry.ATTRIBUTE) {
                AttributeInstance instance = player.getAttribute(attribute);
                if (instance == null) continue;
                for (AttributeModifier modifier : List.copyOf(instance.getModifiers())) instance.removeModifier(modifier);
                attributes.resetBaseValue(CraftAttribute.bukkitToMinecraftHolder(attribute));
            }
        }
    },
    /** After the effects and attributes, which decide the maximum health. */
    HEALTH {
        @Override
        void wipe(Player player) {
            player.setHealth(player.getAttribute(Attribute.MAX_HEALTH).getValue());
            // Setting a scale also turns scaling on, so scaling goes off after it.
            player.setHealthScale(HEALTH_SCALE);
            player.setHealthScaled(false);
        }
    },
    /**
     * On the test Paper's peaceful difficulty vanilla fills saturation every tick; the wipe still sets the
     * saturation a new player has, for a Paper on any other difficulty.
     */
    FOOD {
        @Override
        void wipe(Player player) {
            player.setFoodLevel(FOOD_LEVEL);
            player.setSaturation(SATURATION);
            player.setExhaustion(0);
            player.setSaturatedRegenRate(SATURATED_REGEN_RATE);
            player.setUnsaturatedRegenRate(UNSATURATED_REGEN_RATE);
            player.setStarvationRate(STARVATION_RATE);
        }
    },
    AIR {
        @Override
        void wipe(Player player) {
            player.setMaximumAir(handle(player).getDefaultMaxAirSupply());
            player.setRemainingAir(player.getMaximumAir());
        }
    },
    FIRE {
        @Override
        void wipe(Player player) {
            player.setFireTicks(0);
            player.setVisualFire(TriState.NOT_SET);
        }
    },
    FREEZE {
        @Override
        void wipe(Player player) {
            player.lockFreezeTicks(false);
            player.setFreezeTicks(0);
        }
    },
    COMBAT {
        @Override
        void wipe(Player player) {
            // Bukkit's Entity.setLastDamageCause is deprecated for removal and internal; the server's own player clears it.
            ((CraftPlayer) player).setLastDamageCause(null);
            player.setLastDamage(0);
            player.setKiller(null);
            player.setNoDamageTicks(0);
            player.setMaximumNoDamageTicks(IMMUNE_TICKS);
        }
    },
    DEATH {
        @Override
        void wipe(Player player) {
            player.setLastDeathLocation(null);
            player.setDeathScreenScore(0);
        }
    },
    SCOREBOARD {
        @Override
        void wipe(Player player) {
            Scoreboard main = Bukkit.getScoreboardManager().getMainScoreboard();
            for (Team team : main.getTeams()) team.removeEntry(player.getName());
            main.resetScores(player.getName());
            player.setScoreboard(main);
        }
    },
    ENDER_CHEST {
        @Override
        void wipe(Player player) {
            player.getEnderChest().clear();
        }
    },
    EXPERIENCE {
        @Override
        void wipe(Player player) {
            player.setLevel(0);
            player.setExp(0);
            player.setTotalExperience(0);
        }
    },
    PERSISTENT_DATA {
        @Override
        void wipe(Player player) {
            var data = player.getPersistentDataContainer();
            for (NamespacedKey key : List.copyOf(data.getKeys())) data.remove(key);
        }
    },
    PLAYER_TIME {
        @Override
        void wipe(Player player) {
            player.resetPlayerTime();
            player.resetPlayerWeather();
        }
    },
    BOSS_BAR {
        @Override
        void wipe(Player player) {
            shown(player).forEach(player::hideBossBar);
            Bukkit.getBossBars().forEachRemaining(bar -> bar.removePlayer(player));
        }

        /** The boss bars shown to the player, copied so that hiding one does not disturb the walk. */
        private static List<BossBar> shown(Player player) {
            var shown = new ArrayList<BossBar>();
            player.activeBossBars().forEach(shown::add);
            return shown;
        }
    },
    /**
     * Vanilla gives every player the crafting table recipe, through an advancement that unlocks it right
     * away, so a player who never played already holds a recipe and an advancement.
     */
    RECIPES {
        @Override
        void wipe(Player player) {
            player.undiscoverRecipes(player.getDiscoveredRecipes());
        }
    },
    ADVANCEMENTS {
        @Override
        void wipe(Player player) {
            for (Iterator<Advancement> all = Bukkit.advancementIterator(); all.hasNext(); ) {
                AdvancementProgress progress = player.getAdvancementProgress(all.next());
                for (String criterion : List.copyOf(progress.getAwardedCriteria())) progress.revokeCriteria(criterion);
            }
        }
    },
    /** Every player counts its playing time from its first tick. */
    STATISTICS {
        @Override
        void wipe(Player player) {
            ServerPlayer handle = handle(player);
            ServerStatsCounter stats = handle.getStats();
            for (StatType<?> type : BuiltInRegistries.STAT_TYPE) {
                for (Stat<?> stat : type) {
                    if (stats.getValue(stat) != 0) stats.setValue(handle, stat, 0);
                }
            }
        }
    },
    HELD_SLOT {
        @Override
        void wipe(Player player) {
            player.getInventory().setHeldItemSlot(0);
        }
    },
    /** One respawn point holds a bed or a respawn anchor alike, so clearing it clears both. */
    SPAWN_POINT {
        @Override
        void wipe(Player player) {
            player.setRespawnLocation(null);
        }
    },
    /**
     * A player who never played has no compass target: its compass points at the world spawn Paper sent
     * when it joined. Paper offers no call that clears a target, so the wipe points the compass back at
     * the world spawn and then clears the field Paper keeps the target in.
     */
    COMPASS {
        @Override
        void wipe(Player player) {
            if (player.getCompassTarget() == null) return;
            player.setCompassTarget(Bukkit.getWorlds().getFirst().getSpawnLocation());
            handle(player).compassTarget = null;
        }
    },
    /**
     * Item cooldowns are kept per cooldown group, which Paper cannot list; the wipe clears each item's
     * own group. A custom group comes from items a plugin made, so that plugin clears it on the wipe.
     */
    COOLDOWNS {
        @Override
        void wipe(Player player) {
            ItemCooldowns cooldowns = handle(player).getCooldowns();
            for (Identifier item : BuiltInRegistries.ITEM.keySet()) cooldowns.removeCooldown(item);
            player.setPortalCooldown(0);
            player.setExpCooldown(0);
        }
    },
    ENTITY_FLAGS {
        @Override
        void wipe(Player player) {
            player.setInvulnerable(false);
            player.setSilent(false);
            player.setGravity(true);
            player.setCollidable(true);
            player.setCanPickupItems(true);
            player.setNoPhysics(false);
            player.setSleepingIgnored(false);
            player.setAffectsSpawning(true);
            player.setSneaking(false);
            player.setSprinting(false);
            if (player.hasFixedPose()) player.setPose(Pose.STANDING, false);
        }
    },
    /** A player who joins offline carries no profile properties. */
    APPEARANCE {
        @Override
        void wipe(Player player) {
            player.displayName(null);
            player.playerListName(null);
            player.setPlayerListOrder(0);
            player.setPlayerListHeaderFooter((String) null, null);
            player.setGlowing(false);
            player.setInvisible(false);
            player.setArrowsInBody(0, false);
            player.setBeeStingersInBody(0);
            player.setWaypointColor(null);
            if (!player.getPlayerProfile().getProperties().isEmpty()) {
                // Paper completes a new profile from its profile cache, which can hold the old properties.
                PlayerProfile fresh = Bukkit.createProfileExact(player.getUniqueId(), player.getName());
                fresh.clearProperties();
                player.setPlayerProfile(fresh);
            }
        }

        private static String plain(Component text) {
            return PlainTextComponentSerializer.plainText().serialize(text);
        }
    },
    TAGS {
        @Override
        void wipe(Player player) {
            for (String tag : List.copyOf(player.getScoreboardTags())) player.removeScoreboardTag(tag);
        }
    },
    WORLD_BORDER {
        @Override
        void wipe(Player player) {
            player.setWorldBorder(null);
        }
    },
    /** Paper keeps -1 for a distance the player takes from its world. */
    VIEW_DISTANCE {
        @Override
        void wipe(Player player) {
            player.setViewDistance(-1);
            player.setSendViewDistance(-1);
            player.setSimulationDistance(-1);
        }
    },
    /** The time since the last warning counts up every tick, so the wipe resets the level and the cooldown. */
    WARDEN {
        @Override
        void wipe(Player player) {
            player.setWardenWarningLevel(0);
            player.setWardenWarningCooldown(0);
            player.setWardenTimeSinceLastWarning(0);
        }
    },
    CREDITS {
        @Override
        void wipe(Player player) {
            player.setHasSeenWinScreen(false);
        }
    },
    /** A new player gets a random seed, so the wipe draws a new one. */
    ENCHANTMENT_SEED {
        @Override
        void wipe(Player player) {
            player.setEnchantmentSeed(ThreadLocalRandom.current().nextInt());
        }
    };

    // What a player who never played has, as vanilla and Paper set it.
    private static final float WALK_SPEED = 0.2f;
    private static final float FLY_SPEED = 0.1f;
    private static final double HEALTH_SCALE = 20;
    private static final int FOOD_LEVEL = 20;
    private static final float SATURATION = 5;
    private static final int SATURATED_REGEN_RATE = 10;
    private static final int UNSATURATED_REGEN_RATE = 80;
    private static final int STARVATION_RATE = 80;
    private static final int IMMUNE_TICKS = 20;

    /** Sets this kind of the player's state to what a player who never played has. */
    abstract void wipe(Player player);

    private static ServerPlayer handle(Player player) {
        return ((CraftPlayer) player).getHandle();
    }
}
