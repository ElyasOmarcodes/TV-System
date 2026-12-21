{{flutter_js}}
{{flutter_build_config}}

// Remove the HTML loading screen once Flutter has drawn its first frame.
_flutter.loader.load({
  onEntrypointLoaded: async (engineInitializer) => {
    const appRunner = await engineInitializer.initializeEngine();
    await appRunner.runApp();
    document.getElementById('boot')?.remove();
  },
});
