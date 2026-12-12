package com.typewritermc.playtest.client;

import com.typewritermc.playtest.wire.Payload;
import com.typewritermc.playtest.wire.WireException;
import io.netty.buffer.ByteBuf;
import io.netty.buffer.ByteBufUtil;
import io.netty.handler.codec.DecoderException;
import net.minecraft.network.codec.StreamCodec;
import net.minecraft.network.protocol.common.custom.CustomPacketPayload;
import net.minecraft.resources.Identifier;
import skirout.harness.v1.wire.OnGameConnection;

/** An {@link OnGameConnection} message on the game connection, as Paper sends it; its body is the wire's. */
record GamePayload(OnGameConnection message) implements CustomPacketPayload {
    static final Type<GamePayload> TYPE = new Type<>(Identifier.parse(Payload.CHANNEL));
    static final StreamCodec<ByteBuf, GamePayload> CODEC = StreamCodec.of(
            (buf, payload) -> buf.writeBytes(Payload.body(payload.message)),
            buf -> {
                try {
                    return new GamePayload(Payload.message(ByteBufUtil.getBytes(buf, buf.readerIndex(), buf.readableBytes())));
                } catch (WireException broken) {
                    throw new DecoderException(broken);
                } finally {
                    buf.skipBytes(buf.readableBytes());
                }
            });

    @Override
    public Type<GamePayload> type() {
        return TYPE;
    }
}
