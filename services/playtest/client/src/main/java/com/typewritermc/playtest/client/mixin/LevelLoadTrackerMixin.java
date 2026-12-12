package com.typewritermc.playtest.client.mixin;

import net.minecraft.client.multiplayer.LevelLoadTracker;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.Unique;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;

/**
 * The level is ready once the loading packets of a join arrived, without waiting for the chunk the player stands in.
 * Paper sends chunks only inside a tick, and a stepped Paper runs none while a player of an attempt rejoins: the
 * client must be in the world, and its resume granted, before a tick sends that chunk. The loading screen closes
 * with the join, so a requirement cannot see a gap between a join and a loaded world.
 */
@Mixin(LevelLoadTracker.class)
abstract class LevelLoadTrackerMixin {
    @Unique
    private boolean playtest$loadingPacketsReceived;

    @Inject(method = "startClientLoad", at = @At("HEAD"))
    private void playtest$startsLoading(CallbackInfo info) {
        playtest$loadingPacketsReceived = false;
    }

    @Inject(method = "loadingPacketsReceived", at = @At("TAIL"))
    private void playtest$loadingPacketsArrived(CallbackInfo info) {
        playtest$loadingPacketsReceived = true;
    }

    @Inject(method = "isLevelReady", at = @At("HEAD"), cancellable = true)
    private void playtest$readyWithItsLoadingPackets(CallbackInfoReturnable<Boolean> ready) {
        if (playtest$loadingPacketsReceived) ready.setReturnValue(true);
    }
}
