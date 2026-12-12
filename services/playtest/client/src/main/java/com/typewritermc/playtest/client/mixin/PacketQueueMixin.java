package com.typewritermc.playtest.client.mixin;

import com.typewritermc.playtest.client.Hooks;
import java.util.Queue;
import net.minecraft.network.PacketProcessor;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Redirect;

/** The game's packet loop stops at a step ping until the client ran its tick, as if nothing more were queued. */
@Mixin(PacketProcessor.class)
abstract class PacketQueueMixin {
    @Redirect(method = "processQueuedPackets", at = @At(value = "INVOKE", target = "Ljava/util/Queue;isEmpty()Z"))
    private boolean playtest$stopAtStepPing(Queue<?> queue) {
        return Hooks.packetsHeld() || queue.isEmpty();
    }
}
