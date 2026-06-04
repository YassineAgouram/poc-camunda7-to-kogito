package ma.orange.poc.events;

/**
 * Evenement metier publie sur Kafka a chaque etape de notification.
 *
 * <p>Equivalent Camunda 7 : il n'existait pas de bus d'evenements natif ; l'historique
 * etait conserve dans les tables ACT_HI_*. En cible Kogito, les evenements metier sont
 * emis vers Kafka (topic {@code it-service-events}) pour decoupler les consommateurs
 * (Data Index, audit, notification, etc. - cf. EPIC 2).</p>
 */
public class ServiceEvent {

    private String processInstanceId;
    private String requester;
    private String serviceType;
    private String eventType;   // PROVISIONED, SUCCESS_NOTIFIED, REJECTION_NOTIFIED
    private String ticketId;
    private long timestamp;

    public ServiceEvent() {
    }

    public ServiceEvent(String eventType, String requester, String serviceType, String ticketId) {
        this.eventType = eventType;
        this.requester = requester;
        this.serviceType = serviceType;
        this.ticketId = ticketId;
        this.timestamp = System.currentTimeMillis();
    }

    public String getProcessInstanceId() {
        return processInstanceId;
    }

    public void setProcessInstanceId(String processInstanceId) {
        this.processInstanceId = processInstanceId;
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

    public String getEventType() {
        return eventType;
    }

    public void setEventType(String eventType) {
        this.eventType = eventType;
    }

    public String getTicketId() {
        return ticketId;
    }

    public void setTicketId(String ticketId) {
        this.ticketId = ticketId;
    }

    public long getTimestamp() {
        return timestamp;
    }

    public void setTimestamp(long timestamp) {
        this.timestamp = timestamp;
    }
}
