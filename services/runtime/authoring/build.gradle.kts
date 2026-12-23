plugins {
    id("com.typewritermc.basic-conventions")
    `java-library`
}

// Plans an edit on saved authoring and collects its guards. The Realm and every client that edits it share this code, so
// they cannot drift apart. Storage and the decision to admit an edit stay in the Realm.
dependencies {
    api(project(":typewriter-api"))
    api(project(":formula"))
    implementation(project(":internal-utils"))
    implementation(project(":failures"))
}
