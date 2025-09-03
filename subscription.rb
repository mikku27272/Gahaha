class Subscription < ActiveRecord::Base
  belongs_to :account
  belongs_to :plan
  
  def self.create_temporary_subscription(account)
    subscription = Subscription.new
    subscription.account_id = account.id
    subscription.trial_till = account.created_at.to_date + $SITE_CONFIG['trial_period'].days
    subscription.is_active  = true
    subscription.amount     = 0
    subscription.plan_id    = -1
    subscription.last_payment_at = nil # user never pays before
    subscription.next_payment_at = subscription.trial_till.to_date # when expiration ends, in UTC
    subscription.save!
    
    subscription
  end
  
  # ipn:  PaymentNotification object
  def self.process_ipn ipn
    # https://www.paypalobjects.com/en_US/ebook/subscriptions/Appx-ipn_subscription_variables.html
    
    if (Rails.env == 'production' && ipn.test?) || (!ipn.test? && Rails.env != 'production')
      msg = "Invalid IPN #{Rails.env} but IPN is in mode test = #{ipn.test?}" 
      logger.error ipn
      raise msg
    end

    # only process valid subscription 

    # load the account, subscription, and plan data
    subscription_info = parse_ipn_custom(ipn.custom)
    # account           = Account.find ipn.params['invoice']
    subscription      = find subscription_info['subscription_id']
    
    # subscr_failed
    # subscr_cancel
    # subscr_payment
    # subscr_signup
    # subscr_eot
    # subscr_modify
    
    # Make sure we have the subscr_id and the plan_id
    subscription.subscr_id ||= ipn.params['subscr_id']
    subscription.plan_id     = subscription_info['plan_id'] if subscription.plan_id == -1
    subscription.amount      = ipn.params['amount3'] if subscription.amount == 0
    
    # Process the transaction       
    case ipn.params['txn_type']
    when 'subscr_signup'
      # we already set all the params (subscr_id, plan_id, amount) needed, so don't need
      # to handle anything special here
      
    when 'subscr_payment'
      # extend the subscription's next_payment_at by the plan's subscription_period 
      if ipn.params['payment_status'] == 'Completed' 
        plan  = Plan.find subscription_info['plan_id']
        subscription.last_payment_at = Time.parse(ipn.params['payment_date']).utc.to_date
        # edge case: when account was inactive for a while, got paid, should reset the building cycle again
        if subscription.is_active 
          subscription.next_payment_at = subscription.next_payment_at.utc.to_date + 
                                         (plan.subscription_period).months
        else
          # if subscription is not active, we re-active the subscription, then extend
          # based on the last_payment date
          subscription.next_payment_at = subscription.last_payment_at.to_date + 
                                         (plan.subscription_period).months
        end
        
        subscription.is_active       = true
        subscription.inactive_at     = nil
        subscription.inactive_reason = nil
      else
        # don't need to worry about other stuff, for now.
      end
      
      subscription.payment_status = ipn.params['payment_status']
      
    when 'subscr_failed'
      # mark the subscription is no longer active
      subscription.is_active        = false
      subscription.inactive_at      = Time.now
      subscription.inactive_reason  = 'subscr_failed'

    when 'subscr_cancel'
      subscription.is_active        = false
      subscription.inactive_at      = Time.now
      subscription.inactive_reason  = 'subscr_cancel'
      subscription.subscr_id        = nil

    when 'subscr_modify'
      # don't know what to deal with it right now
    
    
    when 'subscr_eot'
      # end of term of subscription, just let the subscription expired
      # should we clear the subscription ID ?
      
    else
      # other events 
      # just lock up disable the subsription.
      subscription.is_active        = false
      subscription.inactive_at      = Time.now
      subscription.inactive_reason  = ipn.params['txn_type']
    end

    # finally, update the subscription
    subscription.save
  end
  
  def self.parse_ipn_custom( ipn_custom )
    params = {}
    for line in ipn_custom.split('|')
      key, value = *line.scan( %r{^(\w+)\=(.*)$} ).flatten
      params[key] = CGI.unescape(value)
    end
    params
  end
  
  
  
  def is_active?
    today = Time.now.to_date
    return false if !self.is_active

    return true if self.trial_till >= today 
    return true if self.next_payment_at && self.next_payment_at.to_date >= today

    # get here meaning the subscription is not active anymore
    false 
  end
  
  def trial?
    trial_till >= Time.now.to_date
  end
  
end