{ fetchFromGitHub }:
{
  slbounce = fetchFromGitHub {
    owner = "TravMurav";
    repo = "slbounce";
    rev = "c090a8cdafa25e4c99df90f8d6f73f3805d9b397";
    hash = "sha256-eTfO0IhGTvbWwrCRB4j8CtGpHzvmK0Q6KvyqkEFsyCY=";
  };

  arm64Sysreg = fetchFromGitHub {
    owner = "ashwio";
    repo = "arm64-sysreg-lib";
    rev = "d421e249a026f6f14653cb6f9c4edd8c5d898595";
    hash = "sha256-/wuQTS4Z0Gk/s3VjYAqhyAAj1rUVBO5MwRWm+OiF5+Y=";
  };

  gnuEfi = fetchFromGitHub {
    owner = "ncroxon";
    repo = "gnu-efi";
    rev = "8b018e67212957de176292f95718df48f49a418b";
    hash = "sha256-flQJIRPKd0geQRAtJSu4vravJG0lTB6BfeIqpUM5P2I=";
  };

  dtc = fetchFromGitHub {
    owner = "dgibson";
    repo = "dtc";
    rev = "3fbfdd08afd2a7a25b27433f6f5678c0fe694721";
    hash = "sha256-a4GpgmWur5BYi9OA9w7lD0dKjP9tqLdV0bTVS0t+wnc=";
  };
}
