package com.typewritermc.engine.paper.text

import com.typewritermc.engine.minecraft.text.MINI_MESSAGE
import com.typewritermc.engine.minecraft.text.ReportTextFormats
import com.typewritermc.engine.minecraft.text.TextFormatFacts
import com.typewritermc.engine.minecraft.text.TextFormatReport
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Reporter
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf

/** Reports once what this Paper cannot show of rich text, which only another version changes. */
class PaperTextFormats : Reporter<TextFormatReport> {
    override fun reports(engine: Engine): Flow<TextFormatReport> =
        flowOf(TextFormatReport(engine, mapOf(MINI_MESSAGE to TextFormatFacts(unknownTags()))))

    override fun write(
        report: TextFormatReport,
        run: String,
    ): GuardedWrite = ReportTextFormats(report, run)
}
