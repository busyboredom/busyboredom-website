{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    crane.url = "github:ipetkov/crane";
  };
  outputs =
    {
      self,
      nixpkgs,
      crane,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        fmtr = pkgs.nixpkgs-fmt;
        craneLib = crane.mkLib pkgs;
        deps = with pkgs; [
          wasm-pack
        ];
      in
      {
        formatter = fmtr;

        devShells.default = pkgs.mkShell {
          packages =
            with pkgs;
            [
              rustup

              # Needed for some tools like `cargo-outdated`.
              pkg-config
              openssl
            ]
            ++ deps;
        };

        packages.default = craneLib.buildPackage {
          name = "busyboredom";
          version = "0.1.1";
          buildInputs = deps;
          src = ./.;
          RUST_MIN_STACK = "33554434";
          singleStep = true;
          cargoVendorDir = craneLib.vendorCargoDeps {
            src = ./.;
            outputHashes = {
              "git+https://github.com/busyboredom/acceptxmr?branch=main#55cf795f46034f00cb1892ba4257cc5f25fe73f4" =
                "sha256-kn85r0rOf/0YHuEeA3ESDQ+Mqxr0DN9dnTs535GstPE=";
            };
            overrideVendorGitCheckout =
              ps: drv:
              if pkgs.lib.any (p: p.name == "acceptxmr") ps then
                drv.overrideAttrs {
                  # acceptxmr's unused `testing-utils` member references a
                  # nonexistent `README.md`, which breaks crane's `cargo package -l`.
                  postPatch = ''
                    touch testing-utils/README.md
                  '';
                }
              else
                drv;
          };
        };

        nixosModule =
          {
            config,
            lib,
            pkgs,
            ...
          }:
          let
            package = self.packages.${system}.default;

            cfg = config.services.busyboredom-website;
            configFile =
              with cfg;
              pkgs.writeText "config.toml" ''
                data_dir="${dataDir}"
                daemon_url="${daemonUrl}"
              '';
          in
          {
            options = with lib; {
              services.busyboredom-website = {
                enable = mkEnableOption (lib.mdDoc "Personal portfolio website");

                dataDir = mkOption {
                  type = types.str;
                  default = "/var/lib/busyboredom-website";
                  description = lib.mdDoc ''
                    The directory where busyboredom-website stores its data files.
                  '';
                };

                daemonUrl = mkOption {
                  type = types.str;
                  default = "https://node.busyboredom.com:18089";
                  description = lib.mdDoc ''
                    URL of the Monero daemon RPC endpoint used by the AcceptXMR demo.
                  '';
                };

                emailPasswordFile = mkOption {
                  type = types.str;
                  default = "${cfg.dataDir}/email_password.txt";
                  description = lib.mdDoc ''
                    Path to file containing email password for busyboredom-website.
                  '';
                };

                daemonPasswordFile = mkOption {
                  type = types.str;
                  default = "${cfg.dataDir}/daemon_password.txt";
                  description = lib.mdDoc ''
                    Path to file containing daemon password for busyboredom-website.
                  '';
                };

                privateViewkeyFile = mkOption {
                  type = types.str;
                  default = "${cfg.dataDir}/private_viewkey.txt";
                  description = lib.mdDoc ''
                    Path to private viewkey for busyboredom-website.
                  '';
                };

                waitFor = mkOption {
                  type = with types; listOf str;
                  default = [ ];
                  description = lib.mdDoc ''
                    List of systemd services to wait for.
                  '';
                };
              };
            };

            config = lib.mkIf cfg.enable {
              users.users.busyboredomweb = {
                isSystemUser = true;
                group = "busyboredomweb";
                description = "Busyboredom.com website owner";
                home = cfg.dataDir;
                createHome = true;
              };

              users.groups.busyboredomweb = { };

              systemd.services.busyboredomweb = {
                description = "Personal portfolio website";
                after = [ "network.target" ] ++ cfg.waitFor;
                wants = [ "network.target" ] ++ cfg.waitFor;
                wantedBy = [ "multi-user.target" ];
                script = ''
                  export EMAIL_PASSWORD=$(cat ${cfg.emailPasswordFile})
                  export DAEMON_PASSWORD=$(cat ${cfg.daemonPasswordFile})
                  export XMR_PRIVATE_VIEWKEY=$(cat ${cfg.privateViewkeyFile})
                  ${package}/bin/busyboredom --config-file=${configFile}
                '';

                serviceConfig = {
                  User = "busyboredomweb";
                  Group = "busyboredomweb";
                  Restart = "always";
                  SuccessExitStatus = [
                    0
                    1
                  ];
                };
              };
            };
          };
      }
    );
}
