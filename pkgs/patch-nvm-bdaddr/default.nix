{ lib, python3Packages }:
python3Packages.buildPythonApplication {
  pname = "patch-nvm-bdaddr";
  version = "1.0.0";
  format = "pyproject";

  src = lib.cleanSource ./.;

  nativeBuildInputs = [ python3Packages.setuptools ];

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    python -m unittest discover -s tests -v
    runHook postCheck
  '';

  pythonImportsCheck = [ "patch_nvm_bdaddr" ];

  meta = {
    description = "Generate a device-specific QCA WCN6855 Bluetooth NVM image";
    mainProgram = "patch-nvm-bdaddr";
    platforms = lib.platforms.linux;
  };
}
