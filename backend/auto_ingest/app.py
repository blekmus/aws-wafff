import json
import os
import boto3
import urllib.request
import urllib.parse
from datetime import datetime, timezone

waf = boto3.client('wafv2', region_name=os.environ.get('AWS_REGION', 'us-east-1'))
dynamodb = boto3.client('dynamodb', region_name=os.environ.get('AWS_REGION', 'us-east-1'))
ssm = boto3.client('ssm', region_name=os.environ.get('AWS_REGION', 'us-east-1'))

WAF_IP_SET_ID = os.environ['WAF_IP_SET_ID']
WAF_IP_SET_NAME = os.environ['WAF_IP_SET_NAME']
DYNAMODB_TABLE = os.environ['DYNAMODB_TABLE']
SSM_API_KEY_NAME = os.environ.get('SSM_API_KEY_NAME', '/waf-dashboard/abuseipdb-key')
CONFIDENCE_THRESHOLD = int(os.environ.get('CONFIDENCE_THRESHOLD', '90'))
LIMIT = int(os.environ.get('LIMIT', '1000')) # Max IPs to fetch

def get_abuseipdb_key():
    try:
        response = ssm.get_parameter(Name=SSM_API_KEY_NAME, WithDecryption=True)
        return response['Parameter']['Value']
    except Exception as e:
        print(f"Failed to retrieve API key from SSM: {e}")
        raise

def fetch_abuseipdb_ips(api_key):
    url = f"https://api.abuseipdb.com/api/v2/blacklist?confidenceMinimum={CONFIDENCE_THRESHOLD}&limit={LIMIT}"
    req = urllib.request.Request(url, headers={
        'Accept': 'application/json',
        'Key': api_key
    })
    
    try:
        with urllib.request.urlopen(req) as response:
            data = json.loads(response.read().decode())
            return [f"{item['ipAddress']}/32" for item in data.get('data', [])]
    except Exception as e:
        print(f"Failed to fetch from AbuseIPDB: {e}")
        raise

def lambda_handler(event, context):
    try:
        print("Starting AbuseIPDB ingestion...")
        api_key = get_abuseipdb_key()
        
        # 1. Fetch malicious IPs
        malicious_ips = fetch_abuseipdb_ips(api_key)
        if not malicious_ips:
            print("No IPs returned from AbuseIPDB.")
            return {'statusCode': 200, 'body': 'No IPs to process'}

        print(f"Fetched {len(malicious_ips)} IPs with confidence > {CONFIDENCE_THRESHOLD}%")

        # 2. Get current WAF IP Set
        response = waf.get_ip_set(
            Name=WAF_IP_SET_NAME,
            Scope='CLOUDFRONT',
            Id=WAF_IP_SET_ID
        )
        lock_token = response['LockToken']
        current_addresses = set(response['IPSet']['Addresses'])

        # 3. Determine new IPs to add
        new_ips = set(malicious_ips) - current_addresses
        
        if not new_ips:
             print("No new unique IPs to add to the blocklist.")
             return {'statusCode': 200, 'body': 'No new IPs to add'}

        # 4. Update IP Set
        updated_addresses = current_addresses.union(new_ips)
        waf.update_ip_set(
            Name=WAF_IP_SET_NAME,
            Scope='CLOUDFRONT',
            Id=WAF_IP_SET_ID,
            Addresses=list(updated_addresses),
            LockToken=lock_token
        )
        print(f"Added {len(new_ips)} fresh IPs to WAF IP Set.")

        # 5. Log to DynamoDB in a batch
        timestamp = datetime.now(timezone.utc).isoformat()
        
        # DynamoDB batch_write_item handles up to 25 items at a time
        new_ips_list = list(new_ips)
        for i in range(0, len(new_ips_list), 25):
             batch = new_ips_list[i:i+25]
             request_items = [
                 {
                     'PutRequest': {
                         'Item': {
                             'ip_address': {'S': ip},
                             'timestamp': {'S': timestamp},
                             'action': {'S': 'BLOCK'},
                             'reason': {'S': 'abuseipdb-auto'}
                         }
                     }
                 }
                 for ip in batch
             ]
             dynamodb.batch_write_item(RequestItems={DYNAMODB_TABLE: request_items})

        return {
            'statusCode': 200,
            'body': json.dumps(f'Successfully ingested {len(new_ips)} IPs from AbuseIPDB')
        }

    except Exception as e:
         print(f"Error: {str(e)}")
         raise e # Re-raise to ensure EventBridge/CloudWatch registers the failure
