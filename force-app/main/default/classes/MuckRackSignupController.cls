/**
 * @description       : 
 * @author            : Shantanu
 * @group             : 
 * @last modified on  : 09-25-2025
 * @last modified by  : S.T
**/
public without sharing class MuckRackSignupController {
    
    private static final Id PRICEBOOK_ID = null;
    private static final String ENV_PeriodBoundary = 'Anniversary';
    
    public class SignupRequest {
        @AuraEnabled public String product2Id;
        @AuraEnabled public Integer quantity;
        @AuraEnabled public String buyerEmail;   // simple identifier to reuse/fetch Account
        @AuraEnabled public String buyerCompany; // used if we create Account
    }
    public class SignupResult {
        @AuraEnabled public Id accountId;
        @AuraEnabled public Id quoteId;
        @AuraEnabled public Id orderId;
        @AuraEnabled public String message;
    }
    
    // —— Static product Ids ——
    private static final Set<String> MUCKRACK_PRODUCT_IDS = new Set<String>{
        '01tKc000000C7RHIA0', // Starter
            '01tKc000000C7RIIA0', // Standard
            '01tKc000000C7RQIA0'  // Premier
            };                

    // ---------- MAIN METHODS ----------
    
    /**
     * @description This method creates an Account and an Opportunity based on the provided parameters.
     *              It returns a map containing the created Account and Opportunity objects along with their IDs.
     * @return A map with the following keys:
     *         - 'accountId': The ID of the created Account.
     *         - 'acc': The created Account object.
     *         - 'oppObj': The created Opportunity object.
    */
    @AuraEnabled
    public static Map<String,Object> createAccountAndOpportunity( Map<String,Object> mapParams ){
        try {
            Account acc = createAccount( mapParams );
            mapParams.put('accountId', acc.Id );
            mapParams.put('acc', acc );
            Opportunity oppObj = createOpportunity( mapParams );
            mapParams.put('oppObj', oppObj );
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return mapParams;
    }

    /**
     * Creates a quote and an activated order based on the provided parameters.
     *
     * @param pId       The Product2 ID to be used for the quote and order.
     * @param quant     The quantity of the product to be included in the quote and order.
     * @param addOnIds  A list of add-on Product2 IDs to be included in the quote and order.
     * @param accountId The ID of the Account associated with the quote and order.
     * @param oppId     The ID of the Opportunity associated with the quote and order.
     * @return          A SignupResult object containing the Account ID, Quote ID, and a success message.
     * @throws AuraHandledException If the input parameters are invalid or unsupported.
     */
    @AuraEnabled
    public static SignupResult placeQuote(String pId, Integer quant, List<String> addOnIds, String accountId, String oppId ) {
        
        SignupRequest input = new SignupRequest();
        input.product2Id = pId;
        input.quantity = quant;
        
        System.debug(input);
        if (input == null || String.isBlank(input.product2Id) || input.quantity == null || input.quantity <= 0) {
            throw new AuraHandledException('product2Id and a positive quantity are required.');
        }
        if (!MUCKRACK_PRODUCT_IDS.contains(input.product2Id)) {
            throw new AuraHandledException('Unsupported product2Id for this flow.');
        }
        
        // 1) Get Account for Quote
        Account acct = [SELECT Id, Name FROM Account WHERE Id = :accountId];
        
        // 2) Resolve Pricebook + PBE
        Id pricebookId = (PRICEBOOK_ID != null) ? PRICEBOOK_ID : getStandardPricebookId();
        
        PricebookEntry bundlePbe = [
            SELECT Id, Product2Id
            FROM PricebookEntry
            WHERE Pricebook2Id = :pricebookId AND Product2Id = :pId AND IsActive = true
            LIMIT 1
        ];

        Map<String,Object> mapParams = new Map<String,Object>();

        mapParams.put('accountId', acct.Id);
        mapParams.put('accountName', acct.Name);
        mapParams.put('oppId', oppId);
        mapParams.put('pricebookId', pricebookId);
        mapParams.put('bundlePbe', bundlePbe);
        mapParams.put('quant', quant);
        mapParams.put('addOnIds', addOnIds);

        Map<String,Object> mapResult = createQuoteWithBundleWithAddOnsIfAny( mapParams );

        Id quoteId = ( Id )mapResult.get( 'QuoteId' );
        SignupResult res = new SignupResult();
        res.accountId = acct.Id;
        res.quoteId   = quoteId;
        res.message   = 'Quote and Activated Order created.';
        return res;
    }

    /**
     * NOT USED
     * This method adds an add-on node to a quote in Salesforce RCA.
     * It performs the following steps:
     * 1. Constructs a payload for the "configure" endpoint to add the add-on node.
     * 2. Sends the payload to the "configure" endpoint and retrieves the transaction context ID.
     * 3. Uses the transaction context ID to call the "save-instance" endpoint to save the configuration.
     *
     * @param accountId The ID of the Account associated with the quote.
     * @param quoteId The ID of the Quote to which the add-on node will be added.
     * @return A JSON string containing the responses from the "configure" and "save-instance" endpoints.
     * @throws AuraHandledException If the HTTP requests to the endpoints fail or if the transaction context ID is missing.
     */
    @AuraEnabled
    public static String addAddOnNode(Id accountId, Id quoteId) {
        // Generate correlationId (could also come from JS side)
        String correlationId = '123456';
        Decimal unitPrice = 100;
        Integer qty = 5;
        Id relationshipTypeId = '0yoKc000000NbC8IAK';
        Id relatedComponentId = '0dSKc000000MS6aMAG';
        Id sellingModelId = '0jPKc000000h1y2MAA';
        Id parentQliId = '0QLKc000000ZHeIOAW';
        Id addOnProductId = '01tKc000000C7RGIA0';
        Id addOnPbeId = '01uKc000002MwEUIA0';
        
        HttpRequest req = new HttpRequest();
        req.setMethod('POST');
        req.setEndpoint('callout:SalesforceRCA/services/data/v64.0/connect/cpq/configurator/actions/configure');
        req.setHeader('Content-Type', 'application/json');
        
        String startDate = Datetime.newInstance(Date.today(), Time.newInstance(0, 0, 0, 0)).formatGMT('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'');

        
        // Build the "addedObject" for the QuoteLineItem
        Map<String,Object> addOnNode = new Map<String,Object>{
            'id'                       => correlationId,
                'SalesTransactionItemSource'=> correlationId,
                'SalesTransactionItemParent'=> quoteId,
                'PricebookEntry'           => addOnPbeId,
                'ProductSellingModel'      => sellingModelId,
                'PricingTermUnit'          => 'Annual',
                'SubscriptionTerm'         => 1,
                'SubscriptionTermUnit'     => 'Annual',
                'SellingModelType'         => 'Term-Defined',
                'UnitPrice'                => unitPrice,
                'Quantity'                 => qty,
                'StartQuantity'            => 0,
                'EndQuantity'              => qty,
                'Product'                  => addOnProductId,
                'businessObjectType'       => 'QuoteLineItem',
                'BillingFrequency'		   => 'Annual',
                'PeriodBoundary'   		   => ENV_PeriodBoundary,
                'StartDate'        		   => startDate
         };
                    
                    // Build the relationship node
                    Map<String,Object> relNode = new Map<String,Object>{
                        'id'                       => '1234567890',
                            'MainItem'                 => parentQliId,
                            'AssociatedItem'           => correlationId,
                            'ProductRelatedComponent'  => relatedComponentId,
                            'ProductRelationshipType'  => relationshipTypeId,
                            'AssociatedItemPricing'    => 'NotIncludedInBundlePrice',
                            'businessObjectType'       => 'QuoteLineRelationship'
                            };
                                
                                // Wrap into addedNodes array
                                List<Object> addedNodes = new List<Object>{
                                    new Map<String,Object>{
                                        'path'       => new List<Object>{ quoteId, correlationId },
                                            'addedObject'=> addOnNode
                                            },
                                                new Map<String,Object>{
                                                    'path'       => new List<Object>{ quoteId, correlationId, relNode.get('id') },
                                                        'addedObject'=> relNode
                                                        }
                                };
                                    
                                    // Build full request body
                                    Map<String,Object> body = new Map<String,Object>{
                                        'transactionLineId'    => parentQliId,
                                            'transactionId'        => quoteId,
                                            'correlationId'        => correlationId,
                                            'configuratorOptions'  => new Map<String,Object>{
                                                'executePricing'                  => true,
                                                    'returnProductCatalogData'        => true,
                                                    'qualifyAllProductsInTransaction' => true,
                                                    'validateProductCatalog'          => true,
                                                    'validateAmendRenewCancel'        => true,
                                                    'executeConfigurationRules'       => true,
                                                    'addDefaultConfiguration'         => true
                                                    },
                                                        'qualificationContext' => new Map<String,Object>{
                                                            'accountId' => accountId
                                                                },
                                                                    'addedNodes'           => addedNodes
                                                                    };
                                                                        
                                                                        System.debug('Configurator add node payload: ' + JSON.serializePretty(body));
        req.setBody(JSON.serialize(body));
        
        Http h = new Http();
        HttpResponse res = h.send(req);
        
        if (res.getStatusCode() >= 300) {
            throw new AuraHandledException('Add node failed: ' + res.getStatus() + ' ' + res.getBody());
        }
        
        // --- Parse response to get contextId ---
        Map<String,Object> parsed = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
        String contextId = (String) parsed.get('transactionContextId');
        if (String.isBlank(contextId)) {
            throw new AuraHandledException('No transactionContextId found in configure response.');
        }
        
        // --- Call SAVE endpoint ---
        HttpRequest saveReq = new HttpRequest();
        saveReq.setMethod('POST');
        saveReq.setEndpoint('callout:SalesforceRCA/services/data/v64.0/connect/cpq/configurator/actions/save-instance');
        saveReq.setHeader('Content-Type', 'application/json');
        
        // Body must include the contextId from the configure response
        Map<String,Object> saveBody = new Map<String,Object>{
            'contextId' => contextId
                };
                    saveReq.setBody(JSON.serialize(saveBody));
        
        HttpResponse saveRes = h.send(saveReq);
        if (saveRes.getStatusCode() >= 300) {
            throw new AuraHandledException('Save call failed: ' + saveRes.getStatus() + ' ' + saveRes.getBody());
        }
        
        // Return both responses for debugging
        return JSON.serializePretty(new Map<String,Object>{
            'configureResponse' => parsed,
                'saveResponse'      => JSON.deserializeUntyped(saveRes.getBody())
                });
    }

    /**
     * This method adds child nodes for a bundle in the given Salesforce RCA configurator.
     * It performs the following steps:
     * 1. Validates access to the QuoteLineItem object.
     * 2. Queries the QuoteLineItem and ProductRelatedComponent objects to retrieve necessary data.
     * 3. Constructs and sends an HTTP POST request to the RCA configurator's "configure" endpoint.
     * 4. Parses the response to retrieve the transaction context ID.
     * 5. Sends another HTTP POST request to the RCA configurator's "save-instance" endpoint.
     * 6. Returns the responses from both the "configure" and "save-instance" calls.
     *
     * @param mapParams A map containing the following keys:
     *                  - 'quoteId' (Id): The ID of the quote.
     *                  - 'accountId' (Id): The ID of the account.
     *                  - 'addOnIds' (List<Object>): A list of add-on product IDs.
     * @return A map containing the responses from the "configure" and "save-instance" endpoints:
     *         - 'configureResponse': The response from the "configure" call.
     *         - 'saveResponse': The response from the "save-instance" call.
     */
    @AuraEnabled
    public static Map<String,Object> addAddOnNodeForBundle( Map<String,Object> mapParams ) {
        // Generate correlationId (could also come from JS side)

        Id quoteId = ( Id )mapParams.get('quoteId');
        Id accountId = ( Id )mapParams.get('accountId');
        List<Object> addOnIdsObj = ( List<Object> )mapParams.get('addOnIds');
        List<String> addOnIds = new List<String>();
        for( Object obj : addOnIdsObj ){
            addOnIds.add( ( String )obj );
        }
        // Check read access before querying QuoteLineItem
        if (!Schema.sObjectType.QuoteLineItem.isAccessible()) {
            throw new System.SecurityException('Insufficient access to QuoteLineItem object.');
        }
        List<QuoteLineItem> qliList = [ SELECT Id, Product2Id, PricebookEntryId, PricebookEntry.Pricebook2Id FROM QuoteLineItem WHERE QuoteId = :quoteId ];
        QuoteLineItem parentQLI = qliList[0];

        Map<String,ProductRelatedComponent> childProdsVsPrcMap = new Map<String,ProductRelatedComponent>();
        List<ProductRelatedComponent> prcList = [ SELECT Id, ChildProductId, ChildProduct.Name, ParentProductId, Quantity, Sequence, DoesBundlePriceIncludeChild, ProductComponentGroupId, IsComponentRequired, IsQuantityEditable, IsDefaultComponent, ProductRelationshipTypeId FROM ProductRelatedComponent WHERE ParentProductId = :parentQLI.Product2Id ];
        for( ProductRelatedComponent prc : prcList ){
            childProdsVsPrcMap.put( prc.ChildProductId, prc );
        }

        Map<String,Object> prodIdvsPbeMap = new Map<String,Object>();
        List<PricebookEntry> addOnPbe = [ SELECT Id, Product2Id FROM PricebookEntry WHERE Pricebook2Id = :parentQLI.PricebookEntry.Pricebook2Id AND Product2Id IN :addOnIds AND IsActive = true ];
        for( PricebookEntry pbe : addOnPbe ){
            prodIdvsPbeMap.put( pbe.Product2Id, pbe );
        }

        String correlationId;
        Integer qty = 1;
        Id relationshipTypeId;
        Id relatedComponentId;
        Id addOnProductId;
        Id addOnPbeId;
        
        HttpRequest req = new HttpRequest();
        req.setMethod('POST');
        req.setEndpoint('callout:SalesforceRCA/services/data/v64.0/connect/cpq/configurator/actions/configure');
        req.setHeader('Content-Type', 'application/json');
        
        String startDate = Datetime.newInstance(Date.today(), Time.newInstance(0, 0, 0, 0)).formatGMT('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'');
        // Wrap into addedNodes array
        List<Object> addedNodes = new List<Object>();
        for( String addOnId : addOnIds ){
            ProductRelatedComponent prc = ( ProductRelatedComponent )childProdsVsPrcMap.get( addOnId );
            if( prc != null ){
                relationshipTypeId = prc.ProductRelationshipTypeId;
                relatedComponentId = prc.Id;
                addOnProductId = prc.ChildProductId;
                correlationId = prc.ChildProductId;
                // Resolve add-on PBE
                PricebookEntry addOnPbeRec = ( PricebookEntry )prodIdvsPbeMap.get( prc.ChildProductId );
                addOnPbeId = addOnPbeRec.Id;

                // Build the "addedObject" for the QuoteLineItem
                Map<String,Object> addOnNode = new Map<String,Object>{
                    'id'                       => correlationId,
                    'SalesTransactionItemSource'=> correlationId,
                    'SalesTransactionItemParent'=> quoteId,
                    'PricebookEntry'           => addOnPbeId,
                    'BillingFrequency'           => 'Annual',
                    'SubscriptionTerm'         => 1,
                    'PeriodBoundary'   		   => ENV_PeriodBoundary,
                    'Quantity'                 => qty,
                    'Product'                  => addOnProductId,
                    'businessObjectType'       => 'QuoteLineItem',
                    'StartDate'        		   => startDate
                };

                // Build the relationship node
                Map<String,Object> relNode = new Map<String,Object>{
                    'id'                       => correlationId + 'rel',
                    'MainItem'                 => parentQLI.Id,
                    'AssociatedItem'           => correlationId,
                    'ProductRelatedComponent'  => relatedComponentId,
                    'ProductRelationshipType'  => relationshipTypeId,
                    'AssociatedItemPricing'    => 'NotIncludedInBundlePrice',
                    'businessObjectType'       => 'QuoteLineRelationship'
                };

                // Wrap into addedNodes array
                addedNodes.add( 
                    new Map<String,Object>{
                        'path'       => new List<Object>{ quoteId, correlationId },
                        'addedObject'=> addOnNode
                    }
                );
                addedNodes.add(
                    new Map<String,Object>{
                        'path'       => new List<Object>{ quoteId, correlationId, relNode.get('id') },
                        'addedObject'=> relNode
                    }
                );
            } else {
                throw new AuraHandledException('No ProductRelatedComponent found for Add-On Product Id: ' + addOnId);
            }
        }
                    
        
            // Build full request body
        Map<String,Object> body = new Map<String,Object>{
            'transactionLineId'    => parentQLI.Id,
            'transactionId'        => quoteId,
            // 'correlationId'        => correlationId,
            'configuratorOptions'  => new Map<String,Object>{
                'executePricing'                  => true,
                'returnProductCatalogData'        => true,
                'qualifyAllProductsInTransaction' => true,
                'validateProductCatalog'          => true,
                'validateAmendRenewCancel'        => true,
                'executeConfigurationRules'       => true,
                'addDefaultConfiguration'         => true
            },
            'qualificationContext' => new Map<String,Object>{
                'accountId' => accountId
            },
            'addedNodes' => addedNodes
        };                                                               
        System.debug('Configurator add node payload: ' + JSON.serializePretty(body));
        req.setBody(JSON.serialize(body));
        
        Http h = new Http();
        HttpResponse res = h.send(req);
        
        if (res.getStatusCode() >= 300) {
            throw new AuraHandledException('Add node failed: ' + res.getStatus() + ' ' + res.getBody());
        }
        
        // --- Parse response to get contextId ---
        Map<String,Object> parsed = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
        String contextId = (String) parsed.get('transactionContextId');
        if (String.isBlank(contextId)) {
            throw new AuraHandledException('No transactionContextId found in configure response.');
        }
        
        // --- Call SAVE endpoint ---
        HttpRequest saveReq = new HttpRequest();
        saveReq.setMethod('POST');
        saveReq.setEndpoint('callout:SalesforceRCA/services/data/v64.0/connect/cpq/configurator/actions/save-instance');
        saveReq.setHeader('Content-Type', 'application/json');
        saveReq.setTimeout(120000); 
        // Body must include the contextId from the configure response
        Map<String,Object> saveBody = new Map<String,Object>{
            'contextId' => contextId
                };
                    saveReq.setBody(JSON.serialize(saveBody));
        
        HttpResponse saveRes = h.send(saveReq);
        if (saveRes.getStatusCode() >= 300) {
            throw new AuraHandledException('Save call failed: ' + saveRes.getStatus() + ' ' + saveRes.getBody());
        }
        Map<String,Object> mapResult = new Map<String,Object>();
        mapResult.put('configureResponse', parsed);
        mapResult.put('saveResponse', JSON.deserializeUntyped(saveRes.getBody()));
        // Return both responses for debugging
        return mapResult;
    }

    /**
     * This method is an AuraEnabled Apex method that interacts with the RevSalesTrxn API 
     * to perform a PATCH operation on a Quote record. It constructs a graph request 
     * containing the Quote record and its associated data, and then executes the 
     * sales transaction API call.
     *
     * @param mapParams A Map<String, Object> containing input parameters. 
     *                  Expected key: 'quoteId' (Id of the Quote to be updated).
     * @return A Map<String, Object> containing the input parameters.
     *
     * Key Components:
     * - Constructs a RevSalesTrxn.RecordResource for the Quote record.
     * - Constructs a RevSalesTrxn.RecordWithReferenceRequest for the Quote record.
     * - Creates a RevSalesTrxn.GraphRequest containing the Quote record.
     * - Executes the RevSalesTrxn.PlaceSalesTransactionExecutor to perform the API call.
     * - Ensure that the 'quoteId' parameter is provided in the input mapParams.
     */
    @AuraEnabled
    public static Map<String,Object> callPSTAPI_Patch( Map<String,Object> mapParams ) {
        RevSalesTrxn.PricingPreferenceEnum pricingPrefEnum = RevSalesTrxn.PricingPreferenceEnum.SYSTEM;
        RevSalesTrxn.ConfigurationExecutionEnum configurationExecutionEnum = RevSalesTrxn.ConfigurationExecutionEnum.SYSTEM;
        
        Id quoteId = ( Id )mapParams.get('quoteId');
        
        RevSalesTrxn.RecordResource quoteRecord = new RevSalesTrxn.RecordResource(Quote.getSobjectType(), 'PATCH', QuoteId);
        Map<String,Object> quoteFieldValues = new Map<String,Object>();
        quoteRecord.fieldValues = quoteFieldValues;

        RevSalesTrxn.RecordWithReferenceRequest quoteItemRecords = new RevSalesTrxn.RecordWithReferenceRequest('refQuote', quoteRecord);

        List<RevSalesTrxn.RecordWithReferenceRequest> listOfRecords = new List<RevSalesTrxn.RecordWithReferenceRequest>();
        listOfRecords.add(quoteItemRecords);

        RevSalesTrxn.GraphRequest graph = new RevSalesTrxn.GraphRequest('Quote Patch', listOfRecords);

        //Place sales transaction API call
        RevSalesTrxn.PlaceSalesTransactionResponse resp = RevSalesTrxn.PlaceSalesTransactionExecutor.execute(graph, pricingPrefEnum, configurationExecutionEnum, new RevSalesTrxn.ConfigurationOptionsInput(), null);
        System.debug(resp);
        return mapParams;
    }
    
    // ---------- HELPERS ----------
    
    /**
     * Retrieves the ID of the standard price book in the Salesforce org.
     *
     * @return Id The ID of the standard price book.
     */
    private static Id getStandardPricebookId() {
        Pricebook2 std = [SELECT Id FROM Pricebook2 WHERE IsStandard = true LIMIT 1];
        if (std == null) throw new AuraHandledException('Standard Price Book not found.');
        return std.Id;
    }
    
    private static Id placeQuoteWithRest(Id accountId, Id pricebookId, PricebookEntry bundlePbe, Integer qty, List<String> addOnIds) {
        HttpRequest req = new HttpRequest();
        req.setMethod('POST');
        req.setEndpoint('callout:SalesforceRCA/services/data/v64.0/commerce/quotes/actions/place');
        
        Date today = Date.today();
        
        // --- Quote record ---
        Map<String,Object> quoteRec = new Map<String,Object>{
            'attributes'   => new Map<String,Object>{ 'type' => 'Quote', 'method' => 'POST' },
                'Name'         => 'Muck Rack Self-Serve',
                'AccountId'    => accountId,
                'Pricebook2Id' => pricebookId
                };
                    
                    List<Object> records = new List<Object>();
        records.add(new Map<String,Object>{ 'referenceId' => 'refQuote', 'record' => quoteRec });
        
        // --- Parent Bundle QLI ---
        Map<String,Object> bundleRec = new Map<String,Object>{
            'attributes'       => new Map<String,Object>{ 'type' => 'QuoteLineItem', 'method' => 'POST' },
                'QuoteId'          => '@{refQuote.id}',
                'Product2Id'       => bundlePbe.Product2Id,
                'PricebookEntryId' => bundlePbe.Id,
                'Quantity'         => qty,
                'StartDate'        => String.valueOf(Date.today()),
                'BillingFrequency' => 'Annual',
                'PeriodBoundary'   => ENV_PeriodBoundary,
                'SubscriptionTerm' => '1'
                };
                    
                    // --- Add-On Options (nested under the bundle) ---
                    if (addOnIds != null && !addOnIds.isEmpty()) {
                        List<PricebookEntry> addOnPbes = [
                            SELECT Id, Product2Id
                            FROM PricebookEntry
                            WHERE Pricebook2Id = :pricebookId
                            AND Product2Id IN :addOnIds
                            AND IsActive = true
                        ];
                        
                        List<Map<String,Object>> optionRecords = new List<Map<String,Object>>();
                        for (PricebookEntry addOnPbe : addOnPbes) {
                            optionRecords.add(new Map<String,Object>{
                                'attributes'       => new Map<String,Object>{ 'type' => 'QuoteLineItem', 'method' => 'POST' },
                                    'Product2Id'       => addOnPbe.Product2Id,
                                    'PricebookEntryId' => addOnPbe.Id,
                                    'Quantity'         => 1,
                                    'IsOption'         => true,
                                    'StartDate'        => String.valueOf(Date.today()),
                                    'BillingFrequency' => 'Annual',
                                    'PeriodBoundary'   => ENV_PeriodBoundary,
                                    'SubscriptionTerm' => '1'
                                    });
                        }
                        bundleRec.put('ConfiguredItems', new Map<String,Object>{ 'records' => optionRecords });
                    }
        
        records.add(new Map<String,Object>{ 'referenceId' => 'refQLI_Bundle', 'record' => bundleRec });
        
        // --- Request Body ---
        Map<String,Object> body = new Map<String,Object>{
            'pricingPref'        => 'System',
                'configurationInput' => 'Skip',
                'graph'              => new Map<String,Object>{
                    'graphId' => 'createQuote',
                        'records' => records
                        }
        };
            
            req.setBody(JSON.serialize(body));
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000);
        
        Http h = new Http();
        HttpResponse res = h.send(req);
        
        if (res.getStatusCode() >= 300) {
            throw new AuraHandledException(
                'Place Quote failed: ' + res.getStatus() + ' ' + res.getBody()
            );
        }
        
        Map<String,Object> parsed = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
        if (!Boolean.valueOf(String.valueOf(parsed.get('success')))) {
            throw new AuraHandledException(
                'Place Quote returned errors: ' + JSON.serialize(parsed.get('responseError'))
            );
        }
        return (Id) parsed.get('quoteId');
    }

    /**
     * Creates a Quote with a bundle and optional add-ons, if provided.
     * This method performs the following steps:
     * 1. Builds a Quote record and adds it to the transaction graph.
     * 2. Builds a Quote Line Item (QLI) for the bundle product and adds it to the graph.
     * 3. Optionally processes add-ons, creating QLIs for each add-on product.
     * 4. Executes the transaction graph to create the Quote and associated records.
     * 5. Returns the created Quote ID.
     *
     * Note: The method ensures that the platform handles pricing and configuration rules.
     */
    public static Map<String,Object> createQuoteWithBundleWithAddOnsIfAny( Map<String,Object> mapParams ) {

        List<RevSalesTrxn.RecordWithReferenceRequest> listOfRecords = new List<RevSalesTrxn.RecordWithReferenceRequest>();
        Map<String,Object> mapResult = new Map<String,Object>();
        String accountName = ( String )mapParams.get('accountName');
        String pricebookId = ( String )mapParams.get('pricebookId');
        PricebookEntry bundlePbe = ( PricebookEntry )mapParams.get('bundlePbe');
        Integer qty = ( Integer )mapParams.get('quant');
        List<String> addOnIds = ( List<String> )mapParams.get('addOnIds');
        String oppId = ( String )mapParams.get('oppId');

        //build the Quote record
        RevSalesTrxn.RecordResource quoteRecord = new RevSalesTrxn.RecordResource(Quote.getSObjectType(), 'POST');
        quoteRecord.fieldValues = new Map<String, Object>{
            'Name'         =>  'Self-Serve -' + accountName,
            'Pricebook2Id' => pricebookId,
            'OpportunityId' => oppId
        };
        RevSalesTrxn.RecordWithReferenceRequest quoteRef = new RevSalesTrxn.RecordWithReferenceRequest('refQuote', quoteRecord);
        listOfRecords.add( quoteRef );

        // --- Build the Quote Line Item (bundle) ---
        RevSalesTrxn.RecordResource qliRecord = new RevSalesTrxn.RecordResource(QuoteLineItem.getSObjectType(), 'POST');
        qliRecord.fieldValues = new Map<String, Object>{
            'QuoteId'          => '@{refQuote.id}',
            'Product2Id'       => bundlePbe.Product2Id,
            'PricebookEntryId' => bundlePbe.Id,
            'Quantity'         => qty,
            'StartDate'        => String.valueOf(Date.today()),
            // Subscription-related fields
            'BillingFrequency' => 'Annual',
            'PeriodBoundary'   => ENV_PeriodBoundary,
            'SubscriptionTerm' => '1'
        };
        RevSalesTrxn.RecordWithReferenceRequest qliRef = new RevSalesTrxn.RecordWithReferenceRequest('refQuoteItem', qliRecord);
        listOfRecords.add( qliRef );

        if( ! addOnIds.isEmpty() ){
            // Check read access before querying PricebookEntry
            if (!Schema.sObjectType.PricebookEntry.isAccessible()) {
                throw new System.SecurityException('Insufficient access to PricebookEntry object.');
            }
            List<PricebookEntry> addOnPbes = [ SELECT Id, Product2Id FROM PricebookEntry WHERE Pricebook2Id = :pricebookId AND Product2Id IN :addOnIds AND IsActive = true ];
            Map<String,Object> mapAddOnPbes = new Map<String,Object>();
            for( PricebookEntry pbe : addOnPbes ){
                mapAddOnPbes.put( pbe.Product2Id, pbe );
            }
        }

        // --- Build the Graph ---
        RevSalesTrxn.GraphRequest graph = new RevSalesTrxn.GraphRequest( 'createQuote', listOfRecords );
        
        RevSalesTrxn.ConfigurationOptionsInput cInput = new RevSalesTrxn.ConfigurationOptionsInput();
        cInput.addDefaultConfiguration = true;
        cInput.executeConfigurationRules = true;
        cInput.validateAmendRenewCancel = true;
        cInput.validateProductCatalog = true;
        
        // --- Execute (let the platform price it; we’re not passing options yet) ---
        RevSalesTrxn.PlaceSalesTransactionResponse resp =
            RevSalesTrxn.PlaceSalesTransactionExecutor.execute(
                graph,
                RevSalesTrxn.PricingPreferenceEnum.SYSTEM,
                RevSalesTrxn.ConfigurationExecutionEnum.SYSTEM,
                cInput,
                null
            );
        if (!resp.isSuccess) {
            throw new AuraHandledException('Place Quote failed: ' + JSON.serialize(resp.errorResponse));
        }
        mapResult.put('QuoteId', resp.salesTransactionId);
        return mapResult;
    }

    // ---------- SALES CLOUD METHODS ----------

    /**
     * Creates a new Account record with the provided parameters.
     *
     * @param mapParams A map containing the parameters for creating the Account.
     *                  Expected key:
     *                  - 'buyername': The name of the buyer to be set as the Account Name.
     * @return The newly created Account record.
     */
    public static Account createAccount( Map<String,Object> mapParams ){
        Account acc = new Account(
            Name = (String)mapParams.get('buyername')
        );
        insert acc;
        return acc;
    }

    /**
     * Creates a new Opportunity record associated with the given Account.
     *
     * @param mapParams A map containing the parameters required to create the Opportunity.
     *                  - 'acc': An Account object that the Opportunity will be associated with.
     *
     * @return The newly created Opportunity record.
     */
    public static Opportunity createOpportunity( Map<String,Object> mapParams ){
        Account acc = ( Account )mapParams.get('acc');
        Date todayDate = Date.today();
        Opportunity opp = new Opportunity(
            Name = acc.Name + ' - Opportunity -' + String.valueOf( todayDate ),
            AccountId = acc.Id,
            CloseDate = todayDate.addDays(30),
            StageName = 'Discovery'
        );
        insert opp;
        return opp;
    }

    // ---------- STRIPE METHODS ----------

    /**
     * This method handles the logic for creating a Stripe payment session.
     * It takes a map of parameters, processes the sales transaction data, and makes a callout to the Stripe API
     * to create a checkout session. The result of the Stripe API call is added to the input map and returned.
     *
     * @param mapParams A map containing the parameters for the Stripe payment logic. 
     *                  Expected keys include 'salesTransaction' which is a serialized JSON string of a salesTransaction object.
     * @return A map containing the original input parameters along with the result of the Stripe API call under the key 'resultStripe'.
     *
     * Key Steps:
     * - Constructs the request body for the Stripe API call using the sales transaction data.
     * - Iterates over the sales transaction items to build line items for the Stripe checkout session.
     * - Makes a callout to the Stripe API to create a checkout session.
     * - Deserializes the response from Stripe and adds it to the input map.
     *
     * Notes:
     * - The method assumes the currency is USD.
     * - The method uses hardcoded URLs for the success and cancel pages.
     * - The method uses a helper function `makeCalloutToStripe` to perform the HTTP callout.
     */
    @AuraEnabled
    public static Map<String,Object> stripePaymentLogic( Map<String,Object> mapParams ){
        try {
            Map<String,String> CART_ITEMS_MAP = new Map<String,String> {
                '[quantity]' => 'TEXT(IF(Quantity = 0, 1, Quantity))',
                '[price_data][currency]' => 'CurrencyIsoCode',
                '[price_data][product_data][name]' => 'StockKeepingUnit'
            };
            String returnUrl = 'https://storm-70b12f629edfbf.preview.salesforce-experience.com/thank-you-page';
            String cancelUrl = 'https://storm-70b12f629edfbf.preview.salesforce-experience.com/muckrack/';
            String endPoint = 'v1/checkout/sessions';
            String requestString = 'customer=cus_SE5vfcUEj5Qrf5&mode=payment&success_url=' + returnUrl + '&cancel_url=' + cancelUrl;
            String salesTransactionStr = ( String )mapParams.get('salesTransaction');
            salesTransaction salesTransact = (salesTransaction) JSON.deserialize(salesTransactionStr, salesTransaction.class);
            List<String> params = new List<String>();
            for(Integer index = 0; salesTransact.SalesTransactionItem.size() > index; index++){
                SalesTransactionItem item = salesTransact.SalesTransactionItem[index];
                String adjustedPrice = String.valueOf( item.UnitPrice * 100 );
                CART_ITEMS_MAP.put('[price_data][unit_amount]', adjustedPrice);

                for(String key : CART_ITEMS_MAP.keySet()) {
                    String value;
                    if(key == '[price_data][currency]') {
                        value = 'USD';
                    }
                    if(key == '[quantity]') {
                        value = String.valueOf(item.Quantity);
                    }
                    if(key == '[price_data][product_data][name]') {
                        value = (String)item.StockKeepingUnit;
                    }
                    if(key == '[price_data][unit_amount]'){
                        value = (String)CART_ITEMS_MAP.get(key);
                    }
                    params.add('line_items[' + index + ']' + key + '=' + value);
                }
                List<String> paymentMethods = new List<String>{'card'};
                for (Integer i = 0; i < paymentMethods.size(); i++) {
                    params.add('&payment_method_types[' + i + ']=' + paymentMethods[i]);
                }
            }
            params.add('&customer_update[address]=auto');
            System.debug(requestString + String.join(params, '&'));
            String requestBodyStr = requestString + '&' + String.join(params, '&');
            HttpResponse response = makeCalloutToStripe(endPoint, 'POST', requestBodyStr, 'application/x-www-form-urlencoded');
            B2BStripeWrapper.CheckoutSession result = (B2BStripeWrapper.CheckoutSession) JSON.deserialize(response.getBody(), B2BStripeWrapper.CheckoutSession.class);
            System.debug('CREATE CHECKOUT SESSION RESULT === '  + JSON.serialize(result));
            mapParams.put('resultStripe', result);
        }        
        catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return mapParams;
    }

    /**
     * Makes an HTTP callout to the Stripe API using the specified endpoint, method, body, and content type.
     *
     * @param endPoint The relative endpoint to append to the base URL configured in the named credential 'StripeCredential'.
     * @param requestMethod The HTTP method to use for the callout (e.g., 'GET', 'POST', 'PUT', 'DELETE').
     * @param requestBody The body of the HTTP request, typically in JSON format.
     * @param contentType The content type of the request body (e.g., 'application/json').
     * @return HttpResponse The response returned by the Stripe API.
     */
    public static HttpResponse makeCalloutToStripe(String endPoint, String requestMethod, String requestBody, String contentType) {
        Http http = new Http();
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:StripeCredential/' + endPoint);
        req.setMethod(requestMethod);
        req.setHeader('Content-Type', contentType);
        req.setBody(requestBody);

        return http.send(req);
    }
    
    // ---------- WRAPPER CLASSES ----------

    public class SalesTrxnItemRelationship{
        public String RootItem{get;set;}
        public Boolean IsPriceInclusive{get;set;}
        public String RootItemProductSellingModel{get;set;}
        public String RootItemProductCode{get;set;}
        public String MainItem{get;set;}
        public String ProductRelationshipType{get;set;}
        public String id{get;set;}
        public String AssociatedItemPricing{get;set;}
        public String MainItemProduct{get;set;}
        public String businessObjectType{get;set;}
        public String MainItemProductSellingModel{get;set;}
        public String ProductRelatedComponent{get;set;}
        public String RootItemProduct{get;set;}
        public String AssociatedItem{get;set;}
        public String ParentReference{get;set;}
    }
    public class salesTransaction{
        public list<SalesTransactionItem> SalesTransactionItem{get;set;}
        public list<AppUsageAssignment> AppUsageAssignment{get;set;}
        public String StartDate{get;set;}
        public String PricingDate{get;set;}
        public String CurrencyIsoCode{get;set;}
        public String Pricebook{get;set;}
        public Integer TotalAmount{get;set;}
        public String Opportunity{get;set;}
        public String SalesTransactionName{get;set;}
        public String SalesTransactionSource{get;set;}
        public String businessObjectType{get;set;}
        public String id{get;set;}
        public Integer Subtotal{get;set;}
        public String CalculationStatus{get;set;}
        public String Account{get;set;}
        public String EffectiveDate{get;set;}
        public String Status{get;set;}
    }
    public class SalesTransactionItem{
        public String PricebookEntry{get;set;}
        public Integer Subtotal{get;set;}
        public Boolean DerivedPricingAttribute{get;set;}
        public String SalesTransactionItemParent{get;set;}
        public String BillingFrequency{get;set;}
        public String PeriodBoundary{get;set;}
        public Boolean ArePartialPeriodsAllowed{get;set;}
        public Integer Quantity{get;set;}
        public String PriceWaterFall{get;set;}
        public String id{get;set;}
        public String LineItemPath{get;set;}
        public Integer TotalLineAmount{get;set;}
        public Integer NetTotalPrice{get;set;}
        public String EndDate{get;set;}
        public Integer EndQuantity{get;set;}
        public Integer PricingTermCount{get;set;}
        public String StartDate{get;set;}
        public Boolean IsContracted{get;set;}
        public String SellingModelType{get;set;}
        public Integer NetUnitPrice{get;set;}
        public Integer SubscriptionTerm{get;set;}
        public Integer UnitPrice{get;set;}
        public String SalesTransactionItemSource{get;set;}
        public Integer StartQuantity{get;set;}
        public Integer ListPrice{get;set;}
        public list<SalesTrxnItemRelationship> SalesTrxnItemRelationship{get;set;}
        public Boolean ItemIsPrimarySegment{get;set;}
        public Integer TotalPrice{get;set;}
        public String StockKeepingUnit{get;set;}
        public String RevenueCloudPackagingFlag{get;set;}
        public String ItemPath{get;set;}
        public String Product{get;set;}
        public String PricingTermUnit{get;set;}
        public String ProductSellingModel{get;set;}
        public String businessObjectType{get;set;}
        public String ParentReference{get;set;}
        public String ProrationPolicy{get;set;}
    }
    public class AppUsageAssignment{
        public String ParentReference{get;set;}
        public String id{get;set;}
        public String Record{get;set;}
        public String AppUsageType{get;set;}
        public String businessObjectType{get;set;}
    }
    
}