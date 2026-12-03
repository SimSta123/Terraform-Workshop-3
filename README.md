# Terraform Workshop 3 – AWS-Infrastruktur mit GitHub Actions

Dieses Projekt erstellt mit Terraform zwei EC2-Instanzen mit Ubuntu und
Apache. Jede Instanz befindet sich in einem eigenen Subnetz und einer
anderen Availability Zone. Ein öffentlicher Application Load Balancer
nimmt HTTP-Anfragen auf Port 80 an und leitet sie an die registrierten
Instanzen weiter. Die Startseite zeigt die Nummer der antwortenden Instanz.

## Infrastruktur bereitstellen

1. Im GitHub-Repository den Tab **Actions** öffnen.
2. **Terraform Apply** auswählen und über **Run workflow** starten.
3. Nach dem erfolgreichen Lauf in HCP Terraform die Ausgabe `website_url`
   öffnen. Der DNS-Name des Load Balancers steht in `load_balancer_dns`.

## Infrastruktur abbauen

1. Im GitHub-Repository unter **Actions** den Workflow **Terraform Destroy**
   auswählen und über **Run workflow** starten.
2. In HCP Terraform prüfen, ob der Destroy-Lauf erfolgreich abgeschlossen
   wurde.

## Warum brauchen wir Terraform Cloud oder ein anderes Backend bei CI/CD?

Jeder Lauf auf einem GitHub-gehosteten Runner startet in einer frischen
Umgebung. Terraform braucht den State, um seine Konfiguration den bereits
erstellten AWS-Ressourcen zuzuordnen. HCP Terraform speichert diesen State
zentral im Workspace, sodass er zwischen den Workflow-Läufen erhalten bleibt.

Beide Workflows verwenden denselben Workspace. Dadurch kann der
Destroy-Workflow die Ressourcen finden und abbauen, die der Apply-Workflow
erstellt hat. Die State-Sperre verhindert, dass gleichzeitige Vorgänge
denselben State verändern.

## GitHub Repolink:
https://github.com/SimSta123/Terraform-Workshop-3