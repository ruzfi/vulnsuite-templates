import jenkins.model.Jenkins
import hudson.security.FullControlOnceLoggedInAuthorizationStrategy
import hudson.security.HudsonPrivateSecurityRealm

def j = Jenkins.get()
def realm = new HudsonPrivateSecurityRealm(false, false, null)
if (realm.getUser("vsadmin") == null) {
    realm.createAccount("vsadmin", "Vs-Jenkins-4e7a1c93d06b58f2")
}
j.setSecurityRealm(realm)
def strategy = new FullControlOnceLoggedInAuthorizationStrategy()
strategy.setAllowAnonymousRead(false)
j.setAuthorizationStrategy(strategy)
j.save()
