plugins {
    base
}

subprojects {
    version = "1000.0.0"
}

tasks.named("check") {
    dependsOn(subprojects.map { "${it.path}:check" })
}

tasks.register("lint") {
    group = "verification"
    dependsOn(subprojects.map { "${it.path}:lint" })
}
