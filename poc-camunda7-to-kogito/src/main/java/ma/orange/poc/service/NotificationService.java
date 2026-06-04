package ma.orange.poc.service;

import org.eclipse.microprofile.reactive.messaging.Channel;
import org.eclipse.microprofile.reactive.messaging.Emitter;
import org.jboss.logging.Logger;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import ma.orange.poc.events.ServiceEvent;
import ma.orange.poc.model.ServiceRequest;

/**
 * Migration de {@code com.it.workflow.NotifyDelegate} (refus) et
 * {@code com.it.workflow.SuccessDelegate} (succes) de Camunda 7.
 *
 * <p>Nouveaute par rapport a Camunda 7 : chaque notification publie egalement un evenement
 * metier sur Apache Kafka (topic {@code it-service-events}) via SmallRye Reactive Messaging.
 * Cela materialise le decouplage evenementiel attendu dans l'architecture cible (EPIC 2).</p>
 */
@ApplicationScoped
public class NotificationService {

    private static final Logger LOG = Logger.getLogger(NotificationService.class);

    private final ObjectMapper mapper = new ObjectMapper();

    /** Canal sortant declare dans application.properties -> topic Kafka it-service-events. */
    @Inject
    @Channel("service-events")
    Emitter<String> eventEmitter;

    /**
     * Notifie le succes du provisioning (ancien SuccessDelegate).
     */
    public ServiceRequest notifySuccess(ServiceRequest request) {
        request.setStatus("NOTIFIED");
        LOG.infof("[NOTIFY-SUCCESS] demandeur=%s ticket=%s : service provisionne avec succes.",
                request.getRequester(), request.getTicketId());
        publish(new ServiceEvent("SUCCESS_NOTIFIED",
                request.getRequester(), request.getServiceType(), request.getTicketId()));
        return request;
    }

    /**
     * Notifie le refus de la demande (ancien NotifyDelegate).
     */
    public ServiceRequest notifyRejection(ServiceRequest request) {
        request.setStatus("REJECTED");
        LOG.infof("[NOTIFY-REJECT] demandeur=%s : demande de service %s refusee.",
                request.getRequester(), request.getServiceType());
        publish(new ServiceEvent("REJECTION_NOTIFIED",
                request.getRequester(), request.getServiceType(), null));
        return request;
    }

    private void publish(ServiceEvent event) {
        try {
            eventEmitter.send(mapper.writeValueAsString(event));
        } catch (JsonProcessingException e) {
            LOG.error("Echec de serialisation de l'evenement Kafka", e);
        }
    }
}
