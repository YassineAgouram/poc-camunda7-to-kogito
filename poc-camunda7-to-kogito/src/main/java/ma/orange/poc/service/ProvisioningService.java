package ma.orange.poc.service;

import java.util.UUID;

import org.jboss.logging.Logger;

import jakarta.enterprise.context.ApplicationScoped;
import ma.orange.poc.model.ServiceRequest;

/**
 * Migration de {@code com.it.workflow.ProvisioningDelegate} (Camunda 7).
 *
 * <h2>Avant (Camunda 7)</h2>
 * <pre>
 * public class ProvisioningDelegate implements JavaDelegate {
 *     public void execute(DelegateExecution execution) {
 *         // logique de provisioning
 *         execution.setVariable("ticketId", ...);
 *     }
 * }
 * </pre>
 * et dans le BPMN : {@code camunda:class="com.it.workflow.ProvisioningDelegate"}.
 *
 * <h2>Apres (Kogito)</h2>
 * Un simple bean CDI {@code @ApplicationScoped}. La Service Task BPMN reference l'interface
 * {@code ma.orange.poc.service.ProvisioningService} et l'operation {@code provision}.
 * Kogito injecte le bean et appelle la methode ; plus aucune dependance au moteur (pas de
 * DelegateExecution, pas d'API proprietaire), ce qui rend la logique testable unitairement.
 */
@ApplicationScoped
public class ProvisioningService {

    private static final Logger LOG = Logger.getLogger(ProvisioningService.class);

    /**
     * Provisionne automatiquement le service demande (simulation d'appel API).
     *
     * @param request la demande validee
     * @return la meme demande enrichie du ticket et du statut
     */
    public ServiceRequest provision(ServiceRequest request) {
        String ticketId = "IT-" + UUID.randomUUID().toString().substring(0, 8).toUpperCase();
        request.setTicketId(ticketId);
        request.setStatus("PROVISIONED");
        LOG.infof("[PROVISIONING] service=%s demandeur=%s -> ticket=%s",
                request.getServiceType(), request.getRequester(), ticketId);
        return request;
    }
}
