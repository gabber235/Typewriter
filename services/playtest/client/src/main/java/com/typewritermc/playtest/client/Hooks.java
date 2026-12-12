package com.typewritermc.playtest.client;

import net.minecraft.client.Minecraft;
import net.minecraft.client.renderer.GameRenderer;
import net.minecraft.client.renderer.entity.state.EntityRenderState;
import net.minecraft.client.renderer.state.gui.GuiElementRenderState;
import net.minecraft.client.renderer.state.gui.GuiItemRenderState;
import net.minecraft.client.renderer.state.gui.GuiTextRenderState;
import net.minecraft.core.BlockPos;
import net.minecraft.world.entity.Entity;
import net.minecraft.world.item.ItemStack;
import org.lwjgl.sdl.SDLEvents;
import org.lwjgl.sdl.SDL_Event;

/** The one door from the mixins into the client: every game hook lands here and is handed on. */
public final class Hooks {
    private Hooks() {}

    public static void beforeRunTick() {
        Frames.beforeRunTick();
    }

    public static void leavingWorld(Minecraft mc) {
        Session.leavingWorld(mc);
    }

    public static void afterTick(Minecraft mc) {
        Session.afterTick(mc);
        Inputs.afterTick(mc);
    }

    /** Whether the frame acquires a window texture, that is, whether it draws. */
    public static boolean beginFrame(Minecraft mc) {
        return Frames.begin(mc);
    }

    public static boolean draws() {
        return Frames.draws();
    }

    public static void render(Minecraft mc, GameRenderer renderer) {
        if (Frames.draws()) renderer.render();
        Frames.end(mc);
    }

    public static void chat(String text) {
        Perceiver.onChat(text);
    }

    public static void guiText(GuiTextRenderState state) {
        Perceiver.onText(state);
    }

    public static void guiElement(GuiElementRenderState state) {
        Perceiver.onElement(state);
    }

    public static void guiBlur() {
        Perceiver.onBlur();
    }

    public static void beginHud() {
        Perceiver.beginHud();
    }

    public static void enter(String element) {
        Perceiver.enter(element);
    }

    public static void leave() {
        Perceiver.leave();
    }

    private static final OwnInput EVENTS = new OwnInput(
            SDLEvents::SDL_PollEvent, () -> Inputs.device(Minecraft.getInstance()), Session::joined, PlaytestClient.LOG::info);

    /** The game's event poll: only the playtest's own mouse and key events while the player is in a Paper's world. */
    public static boolean pollEvent(SDL_Event event) {
        return EVENTS.poll(event);
    }

    public static void inputFlushed() {
        Inputs.flushed();
    }

    public static boolean pretendsFocus() {
        return Inputs.pretendsFocus();
    }

    public static void itemStack(ItemStack stack) {
        Perceiver.onItemStack(stack);
    }

    public static void guiItem(GuiItemRenderState state) {
        Perceiver.onItem(state);
    }

    public static void itemSlot(String element, int slot) {
        Perceiver.itemSlot(element, slot);
    }

    public static void itemSlotDone() {
        Perceiver.itemSlot(null, -1);
    }

    public static void selectionFrame(boolean drawing) {
        Perceiver.selectionFrame(drawing);
    }

    public static void scoped() {
        Perceiver.onSpyglass();
    }

    public static void blockChanged(BlockPos pos) {
        Perceiver.onBlockChanged(pos);
    }

    public static void entityDrawn(Entity entity, EntityRenderState state) {
        Perceiver.onEntity(entity, state);
    }
}
