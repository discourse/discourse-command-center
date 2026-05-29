export default {
  resource: "admin.adminPlugins.show",
  path: "/plugins",

  map() {
    this.route("commandList", { path: "commands" });
  },
};
