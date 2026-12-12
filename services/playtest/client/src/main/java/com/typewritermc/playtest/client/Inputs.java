package com.typewritermc.playtest.client;

import com.typewritermc.playtest.client.mixin.AbstractContainerScreenAccessor;
import com.typewritermc.playtest.client.mixin.ChatScreenAccessor;
import com.typewritermc.playtest.client.mixin.MouseHandlerAccessor;
import build.skir.internal.MustNameArguments;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.HashSet;
import java.util.Queue;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentLinkedQueue;
import net.minecraft.client.KeyMapping;
import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.screens.ChatScreen;
import net.minecraft.client.gui.screens.inventory.AbstractContainerScreen;
import net.minecraft.core.BlockPos;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.inventory.Slot;
import net.minecraft.world.phys.BlockHitResult;
import net.minecraft.world.phys.EntityHitResult;
import net.minecraft.world.phys.HitResult;
import net.minecraft.world.phys.Vec3;
import skirout.harness.v1.wire.Answer;
import skirout.harness.v1.wire.ClientTask;
import skirout.harness.v1.wire.InputStep;
import skirout.harness.v1.wire.KeyboardKey;
import skirout.harness.v1.wire.Message;
import skirout.harness.v1.wire.Reply;

/**
 * The player's hands: each input the session asks for becomes a script of steps that send window events through the
 * {@link InputDevice}. Steps run only right after a client tick, so the next tick handles what they sent. A step
 * runs first right after the step before it ended, and after that once after every tick until it ends. An input
 * is done once its last step ended and each event it sent reached the game; its answer names the last record the
 * client sent before its first step, so the session tells the records the input caused from the ones before it.
 * Inputs run one after another, in the order they arrived. Render thread only, except {@link #arrive}.
 */
final class Inputs {
    /** Ticks a step waits for the game to answer, such as a screen opening, before it fails. */
    private static final int PATIENCE = 20;

    /** Degrees the view may miss its aim by. */
    private static final double AIM_TOLERANCE = 0.5;

    /** Distance to the point at which walking lets go of the forward key; the player slides the rest. */
    private static final double WALK_RELEASE = 0.35;

    private static final Queue<Arrived> arrived = new ConcurrentLinkedQueue<>();
    private static final Set<KeyboardKey> keysDown = new HashSet<>();
    private static final Set<Integer> buttonsDown = new HashSet<>();
    private static InputDevice device;
    private static Script running;
    private static long clientTicks;

    private Inputs() {}

    /** Whether the window's focus and mouse grab are pretended, because the device cannot give real ones. */
    static boolean pretendsFocus() {
        return !"xtest".equals(System.getProperty("playtest.input", "sdl"));
    }

    /** The session's request {@code request} asks for {@code input}; it starts right after the next tick. Any thread. */
    static void arrive(long request, ClientTask.Input input) {
        arrived.add(new Arrived(request, input));
    }

    /** An input the session asked for under {@code request}, waiting to start. */
    private record Arrived(long request, ClientTask.Input input) {}

    /** A new attempt: drop every input, let go of every key and button, close every screen, take the mouse. */
    static void reset(Minecraft mc) {
        arrived.clear();
        running = null;
        InputDevice hands = device(mc);
        keysDown.forEach(key -> hands.key(key, false));
        buttonsDown.forEach(button -> hands.button(button, false));
        keysDown.clear();
        buttonsDown.clear();
        KeyMapping.releaseAll();
        mc.gui.setScreen(null);
        mc.gui.hud.getChat().discardDraft();
        hands.focus();
        mc.mouseHandler.grabMouse();
    }

    /** Tail of every client tick: moves the running script on, and starts the next input once nothing runs. */
    static void afterTick(Minecraft mc) {
        clientTicks++;
        InputDevice hands = device(mc);
        if (running != null) running.advance(mc, hands);
        while (running == null) {
            Arrived next = arrived.poll();
            if (next == null) return;
            running = new Script(next, Perceiver.sequence());
            running.advance(mc, hands);
        }
    }

    /** The game dropped every queued mouse and key event, the device's own among them. */
    static void flushed() {
        if (device != null) device.flushed();
    }

    /** The device the client's input enters through, opened on first use. */
    static InputDevice device(Minecraft mc) {
        if (device == null) {
            device = InputDevice.open(mc);
            device.focus();
        }
        return device;
    }

    /** One input's steps in order, and the sequence number of the last record sent before its first step. */
    private static final class Script {
        private final long request;
        private final long sequence;
        private final Deque<Step> steps = new ArrayDeque<>();

        Script(Arrived arrived, long sequence) {
            this.request = arrived.request();
            this.sequence = sequence;
            arrived.input().getSteps().forEach(step -> steps.add(step(step)));
        }

        /**
         * Runs steps until one waits on a tick, the last one ended, or one failed. After the last step the
         * input is done once every event it sent reached the game.
         */
        void advance(Minecraft mc, InputDevice hands) {
            while (!steps.isEmpty()) {
                Progress progress = steps.peek().run(mc, hands);
                if (progress == Progress.WAIT) return;
                steps.poll();
                if (progress != Progress.DONE) {
                    finish(progress.failure());
                    return;
                }
            }
            if (!hands.pending()) finish(null);
        }

        private void finish(String failure) {
            running = null;
            var answer = Answer.Companion.createInputDone(MustNameArguments.INSTANCE, sequence, failure);
            PlaytestClient.send(new Message.ReplyWrapper(new Reply(MustNameArguments.INSTANCE, request, answer, null)));
        }
    }

    /** How a step's run went: it ended, it waits on the next tick, or it failed with a reason. */
    private record Progress(boolean ended, String failure) {
        static final Progress DONE = new Progress(true, null);
        static final Progress WAIT = new Progress(false, null);

        static Progress failed(String failure) {
            return new Progress(true, failure);
        }
    }

    private interface Step {
        Progress run(Minecraft mc, InputDevice hands);
    }

    private static Step step(InputStep step) {
        return switch (step) {
            case InputStep.KeyWrapper wrapper -> {
                var key = wrapper.getValue();
                yield (mc, hands) -> {
                    hands.key(key.getKey(), key.getDown());
                    if (key.getDown()) keysDown.add(key.getKey());
                    else keysDown.remove(key.getKey());
                    return Progress.DONE;
                };
            }
            case InputStep.ButtonWrapper wrapper -> {
                var button = wrapper.getValue();
                yield (mc, hands) -> {
                    hands.button(button.getButton(), button.getDown());
                    if (button.getDown()) buttonsDown.add(button.getButton());
                    else buttonsDown.remove(button.getButton());
                    return Progress.DONE;
                };
            }
            case InputStep.ScrollWrapper scroll -> (mc, hands) -> {
                hands.scroll(scroll.getValue().getAmount());
                return Progress.DONE;
            };
            case InputStep.WaitWrapper wait -> new Waiting(wait.getValue().getTicks());
            case InputStep.TypeInChatWrapper type -> new TypingInChat(type.getValue().getText());
            case InputStep.AimAtEntityWrapper aim -> new Aiming(UUID.fromString(aim.getValue().getEntity()), null);
            case InputStep.AimAtBlockWrapper wrapper -> {
                var at = wrapper.getValue().getBlock();
                yield new Aiming(null, new BlockPos(at.getX(), at.getY(), at.getZ()));
            }
            case InputStep.PointAtSlotWrapper point -> new PointingAtSlot(point.getValue().getSlot());
            case InputStep.WalkToWrapper wrapper -> {
                var walk = wrapper.getValue();
                yield new Walking(walk.getX(), walk.getZ(), walk.getMaxTicks());
            }
            default -> (mc, hands) -> Progress.failed("the step " + step + " is none this client knows");
        };
    }

    /** A step that counts the client ticks since it first ran. */
    private abstract static class Timed implements Step {
        private long from = -1;

        final long elapsed() {
            if (from < 0) from = clientTicks;
            return clientTicks - from;
        }
    }

    private static final class Waiting extends Timed {
        private final int ticks;

        Waiting(int ticks) {
            this.ticks = ticks;
        }

        @Override
        public Progress run(Minecraft mc, InputDevice hands) {
            return elapsed() >= ticks ? Progress.DONE : Progress.WAIT;
        }
    }

    /**
     * Opens the chat with its key when it is closed, then types one character after each tick, as a
     * person types, and waits until the chat shows what was typed. Each character is its own edit, so
     * the client asks Paper for suggestions at most once per tick.
     */
    private static final class TypingInChat extends Timed {
        private final int[] characters;
        private boolean opening;
        private String expected;
        private int next;
        private long typedAt;

        TypingInChat(String text) {
            this.characters = text.codePoints().toArray();
        }

        @Override
        public Progress run(Minecraft mc, InputDevice hands) {
            long elapsed = elapsed();
            if (!(mc.gui.screen() instanceof ChatScreen chat)) {
                if (expected != null) return Progress.failed("the chat closed while typing \"" + typed() + "\"");
                if (!opening) {
                    opening = true;
                    hands.key(KeyboardKey.T.INSTANCE, true);
                    hands.key(KeyboardKey.T.INSTANCE, false);
                    return Progress.WAIT;
                }
                return elapsed > PATIENCE ? Progress.failed("the chat key opened no chat in " + PATIENCE + " ticks") : Progress.WAIT;
            }
            String shown = ((ChatScreenAccessor) chat).playtest$input().getValue();
            if (expected == null) expected = shown + typed();
            if (next < characters.length) {
                hands.type(new String(characters, next++, 1));
                typedAt = elapsed;
                return Progress.WAIT;
            }
            if (shown.equals(expected)) return Progress.DONE;
            return elapsed - typedAt > PATIENCE ? Progress.failed("the chat shows \"" + shown + "\", not \"" + expected + "\"") : Progress.WAIT;
        }

        private String typed() {
            return new String(characters, 0, characters.length);
        }
    }

    /**
     * Turns the view with the mouse onto an entity or a block, then checks what the crosshair rests on. It
     * waits for the client to know the entity or to hold the block's chunk, and for the crosshair to rest on
     * the target, as long as its patience lasts: what a probe sent may reach the client a few ticks after
     * the probe was done.
     */
    private static final class Aiming extends Timed {
        private final UUID entity;
        private final BlockPos block;
        private Aim.Direction wanted;
        private long aimedAt;

        Aiming(UUID entity, BlockPos block) {
            this.entity = entity;
            this.block = block;
        }

        @Override
        public Progress run(Minecraft mc, InputDevice hands) {
            long elapsed = elapsed();
            var player = mc.player;
            if (player == null || mc.level == null) return Progress.failed("the player is not in a world");
            if (wanted == null) {
                Vec3 target;
                if (entity != null) {
                    Entity subject = mc.level.getEntity(entity);
                    if (subject == null) {
                        return elapsed > PATIENCE ? Progress.failed("the client knew no entity " + entity + " for " + PATIENCE + " ticks") : Progress.WAIT;
                    }
                    target = subject.getBoundingBox().getCenter();
                } else {
                    if (!mc.level.isLoaded(block)) {
                        return elapsed > PATIENCE ? Progress.failed("the client held no chunk at " + block.toShortString() + " for " + PATIENCE + " ticks") : Progress.WAIT;
                    }
                    target = Vec3.atCenterOf(block);
                }
                aimedAt = elapsed;
                Vec3 eye = player.getEyePosition();
                wanted = Aim.toward(eye.x, eye.y, eye.z, target.x, target.y, target.z);
                turn(mc, hands, wanted);
                return Progress.WAIT;
            }
            // The view turns after the tick that handled the motion, so the tick after it picked with it.
            boolean patient = elapsed - aimedAt <= PATIENCE;
            if (!facing(mc, wanted, AIM_TOLERANCE)) {
                return patient ? Progress.WAIT : Progress.failed("the view did not turn onto the target: " + view(mc) + ", wanted " + wanted);
            }
            HitResult hit = mc.hitResult;
            String missed = entity != null ? missedEntity(hit) : missedBlock(hit);
            if (missed == null) return Progress.DONE;
            if (patient) return Progress.WAIT;
            return Progress.failed("the crosshair rests on " + missed + ", not on " + target(mc) + " (" + view(mc) + ", wanted " + wanted + ")");
        }

        private String target(Minecraft mc) {
            if (block != null) return "the block at " + block.toShortString() + ", which the client holds as " + mc.level.getBlockState(block);
            Entity subject = mc.level.getEntity(entity);
            return subject == null ? "entity " + entity + ", which the client no longer knows" : subject.getType().toShortString() + " at " + subject.position();
        }

        private String missedEntity(HitResult hit) {
            if (hit instanceof EntityHitResult on && on.getEntity().getUUID().equals(entity)) return null;
            return describe(hit);
        }

        private String missedBlock(HitResult hit) {
            if (hit instanceof BlockHitResult on && hit.getType() == HitResult.Type.BLOCK && on.getBlockPos().equals(block)) return null;
            return describe(hit);
        }
    }

    /** Moves the pointer over the open screen's slot for a slot of the player's inventory. */
    private static final class PointingAtSlot extends Timed {
        private final int slot;

        PointingAtSlot(int slot) {
            this.slot = slot;
        }

        @Override
        public Progress run(Minecraft mc, InputDevice hands) {
            long elapsed = elapsed();
            if (!(mc.gui.screen() instanceof AbstractContainerScreen<?> screen) || mc.player == null) {
                return elapsed > PATIENCE ? Progress.failed("no screen with slots opened in " + PATIENCE + " ticks") : Progress.WAIT;
            }
            for (Slot candidate : screen.getMenu().slots) {
                if (candidate.container != mc.player.getInventory() || candidate.getContainerSlot() != slot) continue;
                var origin = (AbstractContainerScreenAccessor) screen;
                double guiX = origin.playtest$leftPos() + candidate.x + 8;
                double guiY = origin.playtest$topPos() + candidate.y + 8;
                var window = mc.getWindow();
                hands.moveTo(guiX * window.getScreenWidth() / window.getGuiScaledWidth(), guiY * window.getScreenHeight() / window.getGuiScaledHeight());
                return Progress.DONE;
            }
            return Progress.failed("the open screen shows no slot for inventory slot " + slot);
        }
    }

    /** Faces a point, holds the forward key, and lets go once the player will slide onto it. */
    private static final class Walking extends Timed {
        private final double x;
        private final double z;
        private final int maxTicks;
        private Aim.Direction facing;
        private boolean walking;

        Walking(double x, double z, int maxTicks) {
            this.x = x;
            this.z = z;
            this.maxTicks = maxTicks;
        }

        @Override
        public Progress run(Minecraft mc, InputDevice hands) {
            long elapsed = elapsed();
            var player = mc.player;
            if (player == null) return Progress.failed("the player is not in a world");
            double remaining = Math.hypot(x - player.getX(), z - player.getZ());
            if (facing == null) {
                var toward = Aim.toward(player.getX(), 0, player.getZ(), x, 0, z);
                facing = new Aim.Direction(toward.yaw(), player.getXRot());
                turn(mc, hands, facing);
                return Progress.WAIT;
            }
            if (!walking) {
                if (!facing(mc, facing, AIM_TOLERANCE)) {
                    return elapsed > PATIENCE ? Progress.failed("the view did not turn toward the point: " + view(mc)) : Progress.WAIT;
                }
                walking = true;
                hands.key(KeyboardKey.W.INSTANCE, true);
                keysDown.add(KeyboardKey.W.INSTANCE);
                return Progress.WAIT;
            }
            if (remaining <= WALK_RELEASE) {
                hands.key(KeyboardKey.W.INSTANCE, false);
                keysDown.remove(KeyboardKey.W.INSTANCE);
                return Progress.DONE;
            }
            if (elapsed > maxTicks) {
                hands.key(KeyboardKey.W.INSTANCE, false);
                keysDown.remove(KeyboardKey.W.INSTANCE);
                return Progress.failed("after " + maxTicks + " ticks the player stands " + String.format("%.2f", remaining) + " blocks from the point");
            }
            return Progress.WAIT;
        }
    }

    /** Sends the mouse motion that turns the view onto {@code wanted}, settling the pointer first after a grab. */
    private static void turn(Minecraft mc, InputDevice hands, Aim.Direction wanted) {
        var player = mc.player;
        var from = new Aim.Direction(player.getYRot(), player.getXRot());
        var motion = Aim.motion(from, wanted, Aim.degreesPerPixel(mc.options.sensitivity().get()));
        if (((MouseHandlerAccessor) mc.mouseHandler).playtest$ignoreFirstMove()) hands.settle();
        hands.move(motion.x(), motion.y());
    }

    private static boolean facing(Minecraft mc, Aim.Direction wanted, double tolerance) {
        var player = mc.player;
        return Math.abs(Aim.wrap(player.getYRot() - wanted.yaw())) <= tolerance && Math.abs(player.getXRot() - wanted.pitch()) <= tolerance;
    }

    private static String view(Minecraft mc) {
        Vec3 eye = mc.player.getEyePosition();
        return String.format("eye %.2f %.2f %.2f, yaw %.1f pitch %.1f", eye.x, eye.y, eye.z, Aim.wrap(mc.player.getYRot()), mc.player.getXRot());
    }

    private static String describe(HitResult hit) {
        return switch (hit) {
            case null -> "nothing";
            case EntityHitResult on -> on.getEntity().getType().toShortString() + " " + on.getEntity().getUUID();
            case BlockHitResult on when hit.getType() == HitResult.Type.BLOCK -> "the block at " + on.getBlockPos().toShortString();
            default -> "nothing";
        };
    }
}
