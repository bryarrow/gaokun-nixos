{ fetchFromGitHub }:
{
  qebspil = fetchFromGitHub {
    owner = "stephan-gh";
    repo = "qebspil";
    rev = "8e4d9e676a3b3afe136cda9b953a2139ff1a32d0";
    hash = "sha256-j4vwZ6tfq8anxz2ULjx6F0tRYzfzPOha/Dx8/drSSbc=";
  };

  gnuEfi = fetchFromGitHub {
    owner = "ncroxon";
    repo = "gnu-efi";
    rev = "1fee8ab566ce91b9cbab9f2c85db96566d79063b";
    hash = "sha256-oIj0aNY4xU5OcO69TTjh5FcWzzkFd6jbenwzVvTXjqo=";
  };

  dtc = fetchFromGitHub {
    owner = "dgibson";
    repo = "dtc";
    rev = "2d10aa2afe35527728db30b35ec491ecb6959e5c";
    hash = "sha256-KZCzrvdWd6zfQHppjyp4XzqNCfH2UnuRneu+BNIRVAY=";
  };
}
