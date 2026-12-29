/// <reference path="../.astro/types.d.ts" />

// The header overrides are copies of Starlight's built-ins and import its internal virtual modules, which
// Starlight ships without types.
declare module "virtual:starlight/user-config" {
	const config: import("@astrojs/starlight/types").StarlightConfig;
	export default config;
}

declare module "virtual:starlight/project-context" {
	const project: Pick<import("astro").AstroConfig, "trailingSlash">;
	export default project;
}

declare module "virtual:starlight/user-images" {
	type ImageMetadata = import("astro").ImageMetadata;
	export const logos: { dark?: ImageMetadata; light?: ImageMetadata };
}

declare module "virtual:starlight/pagefind-config" {
	export const pagefindUserConfig: Partial<
		Extract<
			import("@astrojs/starlight/types").StarlightConfig["pagefind"],
			object
		>
	>;
}
