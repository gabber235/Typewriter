package com.typewritermc.formula

import com.typewritermc.testkit.stuckAfter
import de.infix.testBalloon.framework.core.TestSession
import de.infix.testBalloon.framework.core.testScope

/** What every test of this module runs with: the searches among them take longer at night than the usual minute. */
internal class FormulaTestSession : TestSession(testConfig = DefaultConfiguration.testScope(isEnabled = true, timeout = stuckAfter))
