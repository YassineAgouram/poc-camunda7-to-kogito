package ma.orange.poc.model;

import com.fasterxml.jackson.annotation.JsonInclude;

/**
 * Variable de processus principale.
 *
 * <p>Equivalent Camunda 7 : les variables etaient stockees individuellement dans le moteur
 * (VariableInstance). En Kogito, on privilegie un POJO type unique transporte de tache en tache,
 * serialise en JSON dans la base PostgreSQL (cf. Story 3.3 - modele de variables cible).</p>
 */
@JsonInclude(JsonInclude.Include.NON_NULL)
public class ServiceRequest {

    /** Demandeur (login). */
    private String requester;

    /** Type de service IT demande (ex : VM, ACCES_VPN, BOITE_MAIL...). */
    private String serviceType;

    /** Description libre de la demande. */
    private String description;

    /** Decision du manager : true = accepte, false = refuse. */
    private Boolean approved;

    /** Statut courant : NEW, APPROVED, REJECTED, PROVISIONED, NOTIFIED. */
    private String status;

    /** Identifiant du ticket genere par le provisioning automatique. */
    private String ticketId;

    public ServiceRequest() {
        // requis pour la (de)serialisation Jackson
    }

    public ServiceRequest(String requester, String serviceType, String description) {
        this.requester = requester;
        this.serviceType = serviceType;
        this.description = description;
        this.status = "NEW";
    }

    public String getRequester() {
        return requester;
    }

    public void setRequester(String requester) {
        this.requester = requester;
    }

    public String getServiceType() {
        return serviceType;
    }

    public void setServiceType(String serviceType) {
        this.serviceType = serviceType;
    }

    public String getDescription() {
        return description;
    }

    public void setDescription(String description) {
        this.description = description;
    }

    public Boolean getApproved() {
        return approved;
    }

    public void setApproved(Boolean approved) {
        this.approved = approved;
    }

    public String getStatus() {
        return status;
    }

    public void setStatus(String status) {
        this.status = status;
    }

    public String getTicketId() {
        return ticketId;
    }

    public void setTicketId(String ticketId) {
        this.ticketId = ticketId;
    }

    @Override
    public String toString() {
        return "ServiceRequest{" +
                "requester='" + requester + '\'' +
                ", serviceType='" + serviceType + '\'' +
                ", approved=" + approved +
                ", status='" + status + '\'' +
                ", ticketId='" + ticketId + '\'' +
                '}';
    }
}
