{
  buildGoModule,
  fetchFromGitHub,
}:

buildGoModule (finalAttrs: {
  pname = "mermaid-ascii";
  version = "1.6.2";

  src = fetchFromGitHub {
    owner = "AlexanderGrooff";
    repo = "mermaid-ascii";
    tag = finalAttrs.version;
    hash = "sha256-yZVQoQ9ynCIgHxRuG4FagdWkOtuxkRcF3/1NaMvQzvo=";
  };

  vendorHash = "sha256-S/K6W8KC6YzwZPioucoiwOMd29LPv0J22T3MS0X+W5g=";

  meta.mainProgram = "mermaid-ascii";
})
