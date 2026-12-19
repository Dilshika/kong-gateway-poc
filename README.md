# kong-gateway-poc
What are the expectations of the first edition of kong gateway POC

1. Create a secured gateway to hit the client side traffic instead of the Ingress
2. Authentication
    - Authenticate with two set of Bearer token ( This is a real project barrier I had during my working, I need to do the POC)
3. Allow for allowed routes only


Steps:
1. Install Kong Cli - MacOs - brew install --formula kong/kongctl/kongctl

2. Create configuration file - kong config init

