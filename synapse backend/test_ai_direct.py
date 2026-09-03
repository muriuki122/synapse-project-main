import os
import json
from openai import OpenAI
from dotenv import load_dotenv

load_dotenv()

API_KEY = os.getenv("DEEPSEEK_API_KEY") or os.getenv("OPENAI_API_KEY")
if not API_KEY:
    raise SystemExit("Error: No API key found. Set DEEPSEEK_API_KEY or OPENAI_API_KEY.")
print(f"API Key found: {API_KEY[:10]}...")

client = OpenAI(api_key=API_KEY, base_url=os.getenv("DEEPSEEK_BASE_URL", "https://api.deepseek.com"))

def test_parse():
    text = "Invoice to Jane Doe for 3 hours of design at 2000 per hour"
    
    prompt = f"""
    You are an intelligent data extraction assistant.
    Extract structured invoice information from the following informal text.
    The text might contain typos or be in Swahili/English mix.
    
    Text: "{text}"
    
    Extract:
    - client_name
    - client_email
    - client_phone
    - business_name (sender company)
    - business_email
    - total_amount (numeric)
    - currency (e.g., KES, USD)
    - items (list of description, quantity, price) - if specific items are mentioned. If just a total is given, create one item with description "Service/Goods" and the total price.

    Return ONLY raw JSON. No markdown formatting.
    Keys: client_name, client_email, client_phone, business_name, business_email, total_amount, currency, items.
    """

    try:
        completion = client.chat.completions.create(
            model=os.getenv("DEEPSEEK_MODEL", "deepseek-chat"),
            messages=[
                {"role": "system", "content": "You are a helpful assistant that extracts JSON data from text."},
                {"role": "user", "content": prompt}
            ],
            response_format={ "type": "json_object" }
        )

        text_response = completion.choices[0].message.content
        print("AI Response:")
        print(text_response)
        data = json.loads(text_response)
        return data
    except Exception as e:
        print(f"Error: {e}")

if __name__ == "__main__":
    test_parse()
